# Answer — Exercise 14

**Inject enough liquidity to own >94% of the pool, then redeem into one asset: the per-asset fraction is truncated to zero for LP fractions above 15/16, so the pool pays out the entire reserve of that asset and is left with zero — after which a chain of 1-wei swaps drains every remaining asset.**

## Ground truth

|  |  |
|---|---|
| DeFiHackLabs PoC | `src/test/2024-07/DeFiPlaza_exp.sol` |
| Fork | Ethereum mainnet, block `20240538` |
| Exploit tx | `0xa245deda8553c6e4c575baff9b50ef35abf4c8f990f8f36897696f896f240e3a` |
| Verdict in this curriculum | PASS |

## Root cause

`removeLiquidity(LPamount, outputToken, minOut)` computes, per asset, a fraction `F_` of the reserve scaled by `LPamount / totalSupply`. For an LP amount above 15/16 of the supply, the intermediate fixed-point `F_` is computed by multiplying and then dividing by 16 with truncation, and it rounds **down to zero** — while the code then treats the resulting per-asset amounts as 'everything'. Combined with a `max()`/dust floor, the whole reserve of the chosen asset is paid out and the pool is left with a zero reserve for it. The contract was never designed for a zero reserve; once one asset is empty, the pool's internal pricing divides by that zero-ish balance and the remaining assets can be pulled out one by one with 1-wei swaps (`swap(assetJustDrained → nextAsset, 1)`).

**The wrong guard / variable, named precisely.** The wrong operation is the truncated division that produces `F_` in `removeLiquidity` (a fixed-point fraction computed in a 1/16 denominator that cannot represent shares above 15/16). The missing guards are a minimum reserve per asset (`reserve_i - payout_i >= MIN_RESERVE`) and rounding the payout in the pool's favour.

## Call sequence

1. Flash-borrow a ~$129.6M basket of the pool's assets (Aave v3 + Balancer) — enough to dominate the pool.
2. Swap the pool's other assets on the open market until the pool's ratios match your basket.
3. `addMultiple(tokens, maxAmounts)` with the entire basket: you now hold >94% of the LP supply.
4. `removeLiquidity(allLP, address(0) /* ETH */, 0)`: the fractional math truncates, the ETH leg is emptied completely.
5. With ETH at zero, `swap(0 → SPELL, 1 wei, 0)`; the pool now prices SPELL against a broken state and pays out its entire SPELL reserve.
6. Repeat the 1-wei/1-unit swap chain across the tokens you just drained, each hop emptying the next asset's reserve.
7. Repay the flash loans and keep the drained assets.

## Why the existing guard misses it

Every function is arithmetically correct for the ranges its authors considered: the fraction is a real fraction, the payout is pro-rata, and the swap maths is a well-known curve. The untested boundary is 'fraction so close to 1 that the fixed-point representation loses the remainder', which turns a pro-rata redemption into a full drain and then hands the attacker a pool with a zero denominator.

## Fix (minimal, in the protocol's own style)

Refuse to pay out the last unit of any asset and round in the pool's favour.

```diff
 function removeLiquidity(uint256 LPamount, address outputToken, uint256 minOutputAmount) external returns (uint256) {
     ...
+    require(LPamount < (totalSupply() * 15) / 16, "fraction too large");
     for (uint256 i; i < nTokens; ++i) {
         uint256 out = (reserve[i] * LPamount) / totalSupply();
-        out = out == 0 ? reserve[i] : out;   // 'everything' fallback
+        if (out == 0) out = 1;               // never zero, always at least one unit
+        require(reserve[i] - out >= MIN_RESERVE, "reserve would be depleted");
     }
```

## Invariant that would have caught it

> After every operation, `reserve[i] >= MIN_RESERVE` for all `i`, and for any redemption of share `s`: `reserve[i] - reserve[i] * s / totalSupply >= MIN_RESERVE`.

Expressed as a test, that invariant fails on block `20240538` and passes on the fixed code.

## Verified run on this machine

`forge test --contracts src/test/2024-07/DeFiPlaza_exp.sol` on this machine: `[PASS] testExploit()`. Post-attack balances include `eXRD 484,747.552145288499561921`, `USDC 13,409.070847`, `USDT 13,504.300602`, `DAI 13,413.796569932726805687`, `LINK 1,135.319341267465400134`, i.e. the pool's reserves are gone into the attacker's account.

## Common wrong answers and what they miss

- **"Flash loan price manipulation"** — The flash loan supplies the dominant LP position, but no external price is moved; the drain happens through the pool's own redemption maths.
- **"The pool had no slippage check"** — `minOutputAmount` is the attacker's own parameter; the protocol paid out reserves it should never have released.
- **"Integer overflow"** — Nothing overflows; the failure is truncation toward zero at a boundary.
