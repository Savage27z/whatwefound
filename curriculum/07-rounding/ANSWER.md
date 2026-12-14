# Answer — Exercise 07

**`defund()` prices a redemption off the arithmetic mean of the current and estimated-final FUM sell price and contracts an internal shrink factor per call, so 64 equal slices pay strictly more ETH than one redemption of the same size — and the gap is funded by the pool.**

## Ground truth

|  |  |
|---|---|
| DeFiHackLabs PoC | `src/test/2026-08/USM_exp.sol` |
| Fork | Ethereum mainnet, block `25716149` |
| Exploit tx | `0xfae5e751b8ce01457cbb6b529839f24a0cff50faaabcbd0fd02ca0cf559b050e` |
| Verdict in this curriculum | PASS |

## Root cause

The ETH paid for a redemption is computed from the mean of (a) the pool's current FUM sell price and (b) the price the pool estimates *after* this redemption, and every call also contracts internal state (`adjShrinkFactor`) that moves the curve for the next caller. That midpoint-and-rebase scheme is not *split-invariant*: the estimate and the rounding are re-derived per call, so N small redemptions each get their own favourable midpoint estimate against a state that has already been nudged. Integer truncation compounds the gap. Minting a large FUM position with `fund()` and redeeming it in 64 equal slices therefore returns more ETH than the position cost.

**The wrong guard / variable, named precisely.** The wrong quantity is the *estimated final price* used inside the redemption payout (a midpoint between the pre- and post-trade price) combined with the per-call mutation of the shrink factor. The missing check is a closed-form redemption amount that depends only on (start state, total burned) — and, defensively, a rounding rule that charges truncation to the redeemer rather than to the pool.

## Call sequence

1. Flash-borrow 11,579.978 WETH from Morpho Blue (zero fee).
2. Unwrap to ETH and `fund()` the entire amount, minting one large FUM position (the pool is now heavily leaning on FUM).
3. Redeem it in 64 equal slices of ~971,629 FUM, one `defund()` call each, instead of a single redemption.
4. Each slice is priced with its own midpoint estimate against an already-contracted state, so the sum of the slices exceeds the single-call amount.
5. Rewrap the ETH, repay the flash loan, and keep ~70.83 ETH.

## Why the existing guard misses it

Both the estimate and the shrink factor are honest attempts to make a big redemption behave like a gradual one. The implementation applies them *per call*, so the linearisation error is re-earned on every slice and the rounding always lands on the protocol's side. Nothing is manipulated, no price is moved, and every individual redemption is arithmetically correct for the state it sees.

## Fix (minimal, in the protocol's own style)

Price a redemption in closed form from the starting state, and make rounding split-invariant.

```diff
 function defund(address to, uint256 fumToBurn, uint256 minEthOut) external returns (uint256 ethOut) {
-    uint256 priceNow = _fumSellPrice();
-    uint256 priceAfter = _estimateFumSellPrice(fumToBurn);
-    uint256 effective = (priceNow + priceAfter) / 2;      // re-derived every call
-    ethOut = fumToBurn * effective / 1e18;
+    // integral of the curve over the whole burn, independent of how it is split
+    ethOut = _redeemClosedForm(fumToBurn);
+    require(ethOut <= _maxRedeemable(), "exceeds backing");
+    // round down and accrue the dust to the pool, never to the redeemer
+    accrueDust(fumToBurn * 1e18 - ethOut * 1e18 / _fumSellPrice());
```

## Invariant that would have caught it

> For a fixed starting state and a fixed total amount burned, the ETH paid is independent of the number of calls used: `sum(redemption(x_i)) == redemption(sum(x_i))`, and the pool's ETH balance after equals its closed-form value.

Expressed as a test, that invariant fails on block `25716149` and passes on the fixed code.

## Verified run on this machine

`forge test --contracts src/test/2026-08/USM_exp.sol` on this machine: `[PASS] testExploit()`. Logs: `attacker ETH before: 0.000000000000000000` → `attacker ETH after (net profit): 70.830977367697708372`. The eth/USD oracle reads were identical in every call of the transaction, confirming no price manipulation.

## Common wrong answers and what they miss

- **"Attacker manipulated the FUM price with a flash loan"** — The oracle and the curve state are untouched; the only lever is the number of redemption calls.
- **"Flash loan attack"** — The flash loan supplies capital; the same profit exists with your own ETH, just slower.
- **"Rounding error of a few wei"** — The gap is ~70 ETH, not dust — it compounds because the midpoint estimate and the shrink factor are re-applied per call.
