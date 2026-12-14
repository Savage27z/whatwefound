# vault4626 — ERC-4626 invariant harness

A mock ERC-4626 vault with an entry fee (charged in shares), an exit fee (charged in
assets), a balance-based `totalAssets`, a donation path, a declared-loss path and a
fee-on-transfer asset that can be switched on mid-run.

```
vault4626/
├── foundry.toml
├── src/
│   ├── MockERC20.sol
│   ├── Math.sol
│   ├── FeeOnTransferERC20.sol   # fee switchable at runtime (0–10 %)
│   └── MockERC4626.sol          # the system under test
└── test/
    ├── handler/VaultHandler.sol
    ├── VaultInvariants.t.sol
    └── VaultUnit.t.sol
```

```bash
forge build && forge test -vv
```

## The accounting model

- `totalAssets() == asset.balanceOf(vault)`. Balance-based, so a raw transfer in moves
  the share price — the harness therefore treats donations as **declared yield**.
- Deposits credit **what arrived** (`balanceOf` delta), never the requested amount.
  This is the single line that most fee-on-transfer vault bugs get wrong.
- Fees **leave the vault**: the entry fee is minted as shares to `feeRecipient`, the
  exit fee is paid in assets to `feeRecipient`. Consequently fees can never move the
  share price, which keeps the pps-move invariant sharp. (Vaults that retain fees in
  the pool instead legitimately lift pps by up to `1/(1-fee)` — and by much more when a
  large holder exits — so the band would have to be loosened; that trade-off is why
  this mock pays fees out.)
- Rounding always favours the vault: shares out of `deposit` floor, shares burned by
  `withdraw` ceil. A deposit that would mint zero shares reverts rather than silently
  donating to existing holders.
- `mint()` refuses a short transfer: the share amount is fixed before the transfer, so a
  fee-on-transfer asset would dilute existing holders. That path is explicitly
  unsupported instead of silently broken.
- `simulateLoss(amount)` pushes value out without burning shares: a **declared loss**.

## Invariants

| Invariant | What it means | Why an auditor cares |
| --- | --- | --- |
| `invariant_sharePriceMonotonicExceptDeclaredLoss` | `pps + ghostLossBudget ≥ ghostPpsHighWater`, where `ghostLossBudget` only grows in `simulateLoss` | The share price may only fall when the vault declares a loss. Silent dilution (rounding, fee-on-transfer miscrediting, unbacked share minting) shows up immediately |
| `invariant_convertTotalSupplyIsTotalAssets` | `convertToAssets(totalSupply) == totalAssets` (and `totalAssets == 0` when supply is 0) | The ERC-4626 conversion functions agree with custody. A cached or stale accounting variable fails here |
| `invariant_noSingleTxMoveBeyondFee` | post-call `pps` stays inside the band `[floor, ceil]` the handler opened before the call | "No single-transaction share-price move beyond the declared fee/yield": each binding declares the basis points its own action may move the price (5 bps for rounding, `amount/TVL` for a donation or a loss) |
| `invariant_claimsAreFullyBacked` | `Σ convertToAssets(balance_i) + treasury ≤ totalAssets` and `totalAssets == asset.balanceOf(vault)` | Every outstanding claim is backed. Catches share inflation, double-counted deposits and vault-side token leaks |
| `invariant_handlerExercisedEveryPath` | each binding succeeded at least once | no vacuous green |

Auxiliary ghosts: `ghostPpsHighWater`, `ghostLossBudget`, `ghostPpsFloor/Ceil`,
`depositCalls`, `mintCalls`, `withdrawCalls`, `redeemCalls`, `shareTransfers`,
`donations`, `losses`, `feeToggles`, `rejectedCalls`.

## What this does NOT catch

- **Virtual-share vaults.** OZ v5 `_decimalsOffset` vaults cannot satisfy
  `convertToAssets(totalSupply) == totalAssets` — by design the conversion uses
  `(supply + 10^offset)`. For those, replace it with
  `convertToAssets(totalSupply) ≤ totalAssets` plus `pps` monotonicity, and keep the
  inflation-attack test.
- **Unbounded donation / inflation attack.** The handler caps donations at 20 % of TVL
  because that is the declared yield assumption. A vault with a balance-based
  `totalAssets`, no virtual shares and no deposit cap *is* inflation-attackable by a
  large enough donation; that is a finding, not a harness bug. Remove the cap to
  reproduce it (the `testFuzz_depositThenRedeemNeverProfits` test is the round-trip
  detector for it).
- **Fee-on-transfer on the `mint` path** — refused, not handled.
- **Strategy losses.** Only direct balance loss is modelled. Yearn/Morpho-style vaults
  realise losses through `report()`: bind that instead of `simulateLoss` and let the
  ghost read the reported loss.
- **Real-world ERC-4626 surface**: per-user withdrawal queues, deposit caps, lockups,
  paused state, `maxDeposit`/`maxRedeem` limits, 4626 rounding *direction* compliance
  audits, permit, reentrancy through an ERC-777-style `tokensToSend` hook.
- **Gas, MEV, share-price manipulation via the vault's own oracle.**

## Pointing it at a real protocol

1. **Target.** `targetContract(address(handler))` with `handler` holding the real vault
   (`vm.createSelectFork`). If the vault is behind a router/proxy, target the proxy.
2. **Bindings.** `deposit`, `mint`, `withdraw`, `redeem`, plus the yield entrypoint
   (`report`, `harvest`, `accrueFees`) and the loss entrypoint if it has one. Keep
   `transferShares` bound: share transfers are where claim accounting leaks.
3. **Amount bounds.** Query the vault, never guess:
   `bound(amount, 0, vault.maxDeposit(a))`, `bound(shares, 0, vault.maxRedeem(a))`.
   That removes almost all wasted reverts.
4. **Ghost variables to add.**
   - `ghostPpsHighWater` — ratchet of `totalAssets*1e18/totalSupply` closed after every call.
   - `ghostLossBudget` — `+= amount * 1e18 / totalSupply` whenever the harness declares a
     loss; the monotonicity invariant is `pps + budget ≥ highWater`.
   - `ghostPpsFloor/Ceil` — the per-call band, computed from the *pre-call* state and the
     bps that action may legitimately move.
   - `rejectedCalls` — proof that the handler's bounds are not just always reverting.
5. **Budget.** 45–90 min. The band is the only fiddly part: start with ±5 bps for pure
   rounding and add the bps of any fee/yield the action can create.

## Recorded demonstration: the harness has teeth

Deliberate bug — credit the **requested** amount instead of the received amount in
`_pullAssets` (the classic fee-on-transfer accounting bug):

```solidity
- uint256 before = asset.balanceOf(address(this));
  asset.transferFrom(from, address(this), amount);
- received = asset.balanceOf(address(this)) - before;
+ received = amount;
```

`forge test --mc VaultInvariantsTest` — **FAILS** (2 of 5 invariants, 2-call shrink):

```
[FAIL: pps dropped past the fee band in one call: 1043817871238433063 < 1043817871243047262] invariant_noSingleTxMoveBeyondFee
[FAIL: share price fell faster than the declared loss budget: 1048131812353066898 < 1050000000000000000] invariant_sharePriceMonotonicExceptDeclaredLoss
	[Sequence] (original: 17, shrunk: 2)
		calldata=setTokenFee(uint256) args=[6]
		calldata=deposit(uint256,uint256) args=[0, 6.885e21]
```

(Revert counts move a little between seeds; the verdict does not.)

After reverting — **PASSES**:

```
[PASS] invariant_claimsAreFullyBacked
[PASS] invariant_convertTotalSupplyIsTotalAssets
[PASS] invariant_handlerExercisedEveryPath
[PASS] invariant_noSingleTxMoveBeyondFee
[PASS] invariant_sharePriceMonotonicExceptDeclaredLoss
 VaultInvariantsTest invariants (runs: 256, calls: 16384, reverts: 9)
Suite result: ok. 1 passed; 0 failed; 0 skipped
```
