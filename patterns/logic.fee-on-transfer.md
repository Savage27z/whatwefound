# logic.fee-on-transfer

**When to look for this:** a deposit/repay/bridge path credits `amount` after a `transferFrom` without measuring what actually arrived, on a token set that is configurable (permissionless market listing, `addToken`, "any ERC20" vault, a factory deploying pairs).

## Shape of the bug

The protocol assumes `transferFrom(user, this, amount)` delivers `amount`. With a fee-on-transfer token (tax tokens, reflection tokens, USDT-style with fees routing, some bridged assets) the contract receives `amount - fee`. The credit is nevertheless `amount`, so the user's claim on the protocol exceeds what backs it — the shortfall is paid by the next depositor or by everyone via a drain. The mirror case is on the way out: the protocol sends `amount` and the recipient receives `amount - fee`, which breaks a downstream `require(received == expected)` (DoS/bridge failure) or double-charges a user. A third variant: `balanceOf` used as an accounting input for a token whose balance rebases (positive or negative rebase changes every user's claim at once).

## Where it lives

- Lending markets with permissionless listing (`_supportMarket`, `addAsset`, `listToken`)
- Vaults that accept arbitrary assets (`ERC4626` multi-asset wrappers, "auto-compounders")
- Bridges/escrows that lock `amount` and mint `amount` on the other side
- Batch payouts / airdrops / `disperse` contracts computing `sum(amounts)`
- Any `require(token.balanceOf(this) == expectedBefore + amount)` assertion, which reverts on FoT tokens
- DEX integrations that assume the pool received the full input

## Smell list

1. `token.safeTransferFrom(user, address(this), amount);` followed directly by `credit[user] += amount;` with no `balanceOf` delta.
2. `require(amount == expected)` / `assert(balanceAfter == balanceBefore + amount)` on a transfer path.
3. A token allowlist/registry that can be extended by governance or by anyone, with no FoT/rebase check on listing.
4. `totalAssets`/`totalDeposited` incremented by the nominal `amount` while the transfer may have delivered less.
5. Bridge `deposit` computing the destination mint from the nomimal amount instead of the locked delta.
6. Rebasing tokens (`stETH`, `aToken`, `AMPL`) accepted as collateral where `balanceOf` changes without a transfer event.
7. `skim()` present, which allows recovering the FoT dust but proves the accounting mismatch exists.
8. Batch transfer loops that assume `sum(out) == totalIn`.

## Grep / search strings

```bash
rg -n --glob '*.sol' 'safeTransferFrom\([^;]+\);\s*\n\s*\w+\[[^\]]+\]\s*\+='
rg -n --glob '*.sol' 'balanceBefore|balanceAfter|_before = |_after ='
rg -n --glob '*.sol' 'function (addToken|listToken|supportMarket|addAsset|whitelistToken)'
rg -n --glob '*.sol' 'require\([^)]*==\s*\w*amount|!= \w*amount'
rg -n --glob '*.sol' 'function skim\(|function sync\('
rg -n --glob '*.sol' 'stETH|rebasing|rebase|aToken'
```

## Invariants to break

1. `assert(totalDeposited == token.balanceOf(vault))` after every deposit/withdraw for a token with a nonzero transfer fee (set the fee in the mock and the invariant breaks).
2. `assert(sharesMinted * price <= token.balanceOf(vault))` — shares must be backed by tokens actually received.
3. `assert(sum(balances) <= token.balanceOf(vault))` for rebasing tokens across a negative rebase.
4. Bridge: `assert(mintedOnDest == lockedOnSource)` after a deposit of an FoT token.

## Attack recipe

1. Find a listing path that accepts an arbitrary token, or a token set whose FoT status will change (a proxy upgrade setting a fee, or a bridged token that starts charging).
2. Deposit `D` of the token. The protocol credits `D` but received `D - fee`.
3. Immediately withdraw/borrow `D`. The `fee` is taken from the pool's other depositors — repeat until the pool is drained.
4. If the listing is permissionless, deploy a token with a 99% fee (or a token whose `transferFrom` moves nothing at all — see `logic.unchecked-return`) and use it as collateral.
5. For the rebasing variant, wait for a negative rebase and withdraw at the pre-rebase claim.

## False positives

- The code measures the delta (`uint256 before = token.balanceOf(this); ...; uint256 received = token.balanceOf(this) - before;`) and credits `received`.
- The token set is a hard-coded, curated allowlist (USDC/WETH/DAI) with no upgradeable fee switch.
- `totalAssets` is derived from `balanceOf`, so the FoT loss is socialised *by design* and documented.
- The protocol reverts on FoT tokens explicitly (`require(received == amount)`), turning it into a supported-token constraint rather than a theft.

## Confirmed examples

1. **Bridge/escrow FoT mismatch class** — documented in the SWC-style guidance on token behaviours and OpenZeppelin's `SafeERC20` notes (the library handles return values but *not* delivered amounts; the docs state that fee-on-transfer tokens must be handled by measuring balances). https://docs.openzeppelin.com/contracts/4.x/api/token/erc20
2. **Uniswap V2 pair `_mintFee`/`skim`** — the canonical demonstration that protocols must derive reserves from measured balances (`sync`) rather than assumed amounts; `skim` exists precisely because donations/FoT create a balance/accounting gap. https://docs.uniswap.org/contracts/v2/reference/smart-contracts/pair

*Note: I could not verify a named mainnet incident whose published root cause is exclusively fee-on-transfer credit inflation; most such cases are reported as "unsupported token" incidents without a public post-mortem. The two references above are verified documentation.*
