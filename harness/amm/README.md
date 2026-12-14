# amm — constant-product pool invariant harness

A Uniswap-V2-shaped pool: 0.30 % fee, LP shares with locked minimum liquidity, and
reserves updated from **measured balance deltas** so a hookable / fee-on-transfer token
cannot desync accounting. `HookableERC20` can skim up to 3 % of every transfer, and the
handler switches that on and off mid-run.

```
amm/
├── foundry.toml
├── src/
│   ├── MockERC20.sol
│   ├── HookableERC20.sol        # switchable transfer hook (burn or fee sink)
│   ├── Math.sol
│   └── ConstantProductPool.sol  # the system under test
└── test/
    ├── handler/AmmHandler.sol
    ├── AmmInvariants.t.sol
    └── AmmUnit.t.sol
```

```bash
forge build && forge test -vv
```

## Invariants

| Invariant | What it means | Why an auditor cares |
| --- | --- | --- |
| `invariant_kNeverDecreasesPerLpShare` | `(r0*r1)/L²` never falls below its running high-water (integer dust only) | The literal "k never decreases" breaks every time liquidity is added or removed (k ∝ L²). Normalising by `L²` gives the same statement *and* survives LP deposits/withdrawals: only fees can raise it |
| `invariant_swapNeverLowersK` | `kAfter ≥ kBefore` recorded at call time for every swap, plus the min ratio over the run ≥ 1 | The direct form of the invariant, measured on the swap path only |
| `invariant_reservesMatchBalances` | `reserve_i == token_i.balanceOf(pool)` | Accounting equals custody. Any path that moves tokens without updating reserves — or credits an amount that was partly skimmed — fails here |
| `invariant_lpClaimsAreBackedByReserves` | `Σ floor(lp_i·r/L) + locked minimum ≤ r` for both tokens, and `totalSupply == Σ lpBalance + MINIMUM_LIQUIDITY` | An LP can never redeem more than its pro-rata cut of what the pool holds; no LP can be created out of thin air |
| `invariant_swapsChargeTheFee` | the quoted output equals the `feeBps` formula **and** is strictly below the fee-free constant-product output | `k` monotonicity alone does **not** prove a fee is charged — a zero-fee pool also never lowers k. This is the invariant that catches "the fee got dropped" |
| `invariant_handlerExercisedEveryPath` | add / remove / swap / hook-change each succeeded at least once | no vacuous green |

Auxiliary ghosts: `ghostKHighWater`, `ghostMinSwapRatio`, `ghostKDecreaseSeen`,
`addCalls`, `removeCalls`, `swapCalls`, `hookChanges`, `rejectedCalls`.

## What this does NOT catch

- **Price manipulation / TWAP.** A constant-product pool is trivially manipulable; the
  invariants here say the pool's *accounting* is sound, not that its price is safe.
- **Sandwich / MEV, routing, multi-hop, flash loans.** All out of scope; the router and
  arbitrageurs are modelled only as "someone calls swap".
- **Concentrated liquidity / tick math** — this is a V2 shape. For V3 bind the pool and
  assert `liquidityNet`, tick crossings and fee-growth globals instead of `k`.
- **Donations.** The pool asserts `reserve == balance`. A raw transfer to the pool
  desyncs it until `sync()` is called (Uniswap V2 semantics). The handler deliberately
  has no donation binding, precisely so the equality stays meaningful.
- **Protocol fee split, LP token as collateral, rebalancing/burn, skim.**
- **Fee correctness above 1 wei.** At reserves small enough that output < ~1e6 base
  units the 0.3 % fee rounds to zero, so the strict inequality is only asserted where
  integer arithmetic can express it.
- **LP impermanent loss.** "An LP can never redeem more than it contributed" is asserted
  for a *round trip* in `AmmUnit.t.sol` (add then remove in one transaction). Over time
  an LP can legitimately be worth more or less than it contributed, so it is not stated
  as a state invariant — only the pro-rata claim bound is.

## Pointing it at a real protocol

1. **Target.** Either the pair itself (`UniswapV2Pair`, `PancakePair`) or, better, the
   **router**, with a forked mainnet (`vm.createSelectFork`) so the token addresses,
   decimals and hooks are real. Target the router if you care about routing/slippage;
   target the pair if you care about reserves and LP accounting.
2. **Bindings.** `swapExactTokensForTokens`, `addLiquidity`, `removeLiquidity`,
   `sync`, and one binding per token hook you want to fuzz. Bound `amountIn` by the
   actor's balance and pass the protocol's own quote (`getAmountsOut`) as `minOut`
   sometimes and an inflated `minOut` other times so the guard is exercised.
3. **Ghost variables to add.**
   - `ghostKHighWater` — normalised `r0*r1/L²`, closed after every call.
   - `ghostMinSwapRatio` — min over the run of `kAfter/kBefore` for swaps only
     (compute before/after **inside** the binding, because other calls change k too).
   - `ghostKDecreaseSeen` — a boolean set in the swap binding; makes the failure
     message name the offending call.
   - per-LP `sharesIssued` / `sharesRedeemed` if you want to bound extraction per actor.
4. **Budget.** ~1 hour. The normalised-k trick is the part people get wrong: asserting
   plain `k` across `addLiquidity`/`removeLiquidity` produces immediate false positives.

## Recorded demonstration: the harness has teeth

Deliberate bug — stop applying the fee to the swap input:

```solidity
- uint256 amountInWithFee = amountIn * (BPS - feeBps);
+ uint256 amountInWithFee = amountIn * BPS;   // fee silently removed
```

`forge test --mc AmmInvariantsTest` — **FAILS**:

```
[FAIL: swap quote does not match feeBps: 19897939880384618881 != 19838835333080091166] invariant_swapsChargeTheFee
 AmmInvariantsTest invariants (runs: 256, calls: 16384, reverts: 143)
Suite result: FAILED. 0 passed; 1 failed; 0 skipped
```

(Revert counts move a little between seeds; the pass/fail verdicts do not.)

Note what stayed green: `invariant_kNeverDecreasesPerLpShare`, `invariant_swapNeverLowersK`
and `invariant_reservesMatchBalances`. Removing the fee does **not** lower k — that is
exactly why the fee-accounting invariant has to exist separately. After reverting —
**PASSES**:

```
[PASS] invariant_handlerExercisedEveryPath
[PASS] invariant_kNeverDecreasesPerLpShare
[PASS] invariant_lpClaimsAreBackedByReserves
[PASS] invariant_reservesMatchBalances
[PASS] invariant_swapNeverLowersK
[PASS] invariant_swapsChargeTheFee
 AmmInvariantsTest invariants (runs: 256, calls: 16384, reverts: 151)
Suite result: ok. 1 passed; 0 failed; 0 skipped
```
