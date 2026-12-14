# Answer — Exercise 16

**DIP taxes transfers, so sending it to the pair delivers less than the pair is told; `skim()` removes the surplus and `sync()` re-writes the reserve to the smaller balance — lowering the DIP side of the curve for free, after which the attacker's remaining DIP buys almost the entire AIC reserve.**

## Ground truth

|  |  |
|---|---|
| DeFiHackLabs PoC | `src/test/2026-06/DIP_exp.sol` |
| Fork | BNB Chain, block `104598278` |
| Exploit tx | `0x1c09395848a87069c9d6ddbe5adc6249510aba7a2a83479a74b4280cafb5fb29` |
| Verdict in this curriculum | PASS |

## Root cause

PancakeSwap V2 pairs keep `reserve0/1` as separate accounting from `balanceOf(pair)`, and `sync()` lets anyone reset the reserves to the current balances. DIP charges a fee on transfer, so a transfer of `x` delivers less than `x`; by sizing the transfer to net a chosen amount and then `skim`ping the surplus to a third-party address and calling `sync()`, the attacker lowers the pair's recorded DIP reserve while no AIC leaves the pool. The constant-product price of DIP against AIC therefore jumps, and the attacker's remaining DIP (bought at the honest price) is sold into that distorted curve for nearly the whole AIC reserve.

**The wrong guard / variable, named precisely.** The wrong assumption is 'tokens transferred in equal the amount the pair adds to its reserve'. The concrete missing piece is measuring the balance delta around `transfer` and using that (not `amountIn`) when updating reserves, i.e. `sync()` must not be callable in a way that lets a taxed transfer shrink a reserve, and the pair should refuse tokens that report success while delivering less.

## Call sequence

1. Flash-swap 19,000,000 AIC out of the AIC/NEX pair.
2. Swap the AIC into DIP through the AIC/DIP pair, receiving DIP at the honest curve price.
3. Transfer `dipNetToPair * 100 / 94` DIP to the AIC/DIP pair: after the 6% tax the pair's balance rises by the intended `dipNetToPair`, while the router's accounting and the pair's reserves diverge.
4. Call `skim(router)` to send the excess DIP out of the pair, then `sync()` to reset `reserve` to the now-smaller DIP balance — the DIP reserve is lower than before with no AIC paid out.
5. Swap the remaining DIP into the distorted pair: it buys nearly the entire AIC reserve.
6. Repay the AIC flash swap (amount + 0.25% Pancake fee) and swap the residual AIC into USDC.

## Why the existing guard misses it

The pair is a faithful implementation of Uniswap V2, including the `skim`/`sync` escape hatches that are safe for well-behaved ERC-20s. The DIP token is also behaving as designed (its tax is a feature). The composition breaks the curve's meaning: reserves are supposed to be the pool's assets, and here they can be reduced by a transfer's tax rather than by a trade.

## Fix (minimal, in the protocol's own style)

Never let a settlement shrink the curve without paying out the other side; measure transfers, not intentions.

```diff
 // pair-side (or a wrapper pair) reserve update
-    reserve0 = balance0; reserve1 = balance1;   // sync() trusts balances
+    require(balance0 >= reserve0 && balance1 >= reserve1, "reserve may not shrink");
+    // and in swap(): credit only the measured delta
+    uint256 received = IERC20(tokenIn).balanceOf(address(this)) - reserveIn;
+    require(received >= amountIn, "fee-on-transfer token not supported");
```

## Invariant that would have caught it

> `reserve0 * reserve1` is non-decreasing across any sequence of calls that does not pay out tokens, and `reserve_i <= balanceOf(pair, token_i)` at all times.

Expressed as a test, that invariant fails on block `104598278` and passes on the fixed code.

## Verified run on this machine

`forge test --contracts src/test/2026-06/DIP_exp.sol` on this machine: `[PASS] testExploit()` with `Attacker Before exploit USDC Balance: 0.0` → `USDC profit: 111102.040333740421272058`.

## Common wrong answers and what they miss

- **"Price manipulation via a big swap"** — A large swap alone does not break the curve; the reserve is reduced *without* a swap.
- **"The flash loan created the profit"** — The flash loan is working capital; the profit exists because the reserve was lowered for free.
- **"Reentrancy on the pair"** — No callback is re-entered; `skim`/`sync` are ordinary public functions.
