# Answer — Exercise 09

**The oracle prices the Balancer LP token from the pool's live rate, which is temporarily ~3× too high while the attacker's own `exitPool` is in progress; inside that window the attacker flips its second collateral to non-collateral and withdraws it, then liquidates itself cheaply once the price normalises.**

## Ground truth

|  |  |
|---|---|
| DeFiHackLabs PoC | `src/test/2023-06/Sturdy_exp.sol` |
| Fork | Ethereum mainnet, block `17460609` |
| Exploit tx | `0xeb87ebc0a18aca7d2a9ffcabf61aa69c9e8d3c6efade9e2303f8857717fb9eb7` |
| Verdict in this curriculum | PASS |

## Root cause

`SturdyOracle.getAssetPrice(cB_stETH_STABLE)` derives the collateral price from the Balancer meta-stable pool's instantaneous `getRate()`. During `Balancer.exitPool`, the Vault sends ETH/wstETH to the recipient (the attacker's contract) *before* it completes the burn, so the pool's own accounting is mid-flight and `getRate()` reports a value roughly 3× too high. The attacker's `receive()` callback runs exactly there: it calls `lendingPool.setUserUseReserveAsCollateral(csteCRV, false)`, and because the inflated LP price makes the remaining collateral look sufficient, the second collateral can be released. After the exit completes the price returns to normal, the position is underwater, and the attacker liquidates it for the (now cheap) LP collateral.

**The wrong guard / variable, named precisely.** The wrong input is the oracle's use of the pool's **live rate during a state transition** — i.e. reading `getRate()` (or equivalent reserve-derived price) instead of a value snapshotted outside any join/exit. The missing guard is a reentrancy/consistency check on the price consumer side (`_ensureNotInVaultContext`) or on Sturdy's collateral toggle.

## Call sequence

1. Flash-borrow 50,000 wstETH + 60,000 WETH from Aave v3.
2. Deposit 1,100 ETH into the Lido Curve pool to mint ~1,023 steCRV, and add 50,000 wstETH + 57,000 WETH to the Balancer B-stETH-STABLE pool to mint ~109,517 BPT.
3. Deposit 1,000 steCRV and 233 BPT into Sturdy as collateral and borrow ~513 WETH.
4. Call `Balancer.exitPool` with your entire BPT position. The Vault transfers ETH to your contract first.
5. In `receive()`, with the oracle reporting the inflated BPT price, call `setUserUseReserveAsCollateral(csteCRV, false)` and withdraw the 1,000 steCRV.
6. After the exit, the price normalises. Your position is now under-collateralized; liquidate it yourself, repaying ~236 WETH to recover the 233 BPT.
7. Remove the BPT liquidity for ~106 wstETH + ~120 WETH, repay Aave, and keep the difference.

## Why the existing guard misses it

Each subsystem is behaving as designed: Balancer's exit does send funds before settling (that is its documented callback order), and Sturdy's oracle faithfully reports what the pool says. The composition is unsound because the price is consumed *while* it is transitional, and because a collateral-status change is allowed in that same window.

## Fix (minimal, in the protocol's own style)

Make the LP price non-readable inside a Vault context, and forbid collateral changes while any exit is in flight.

```diff
 function getPrice(address asset) public view returns (uint256) {
-    return _rateFromBalancerPool(asset);
+    (bool locked, ) = BALANCER_VAULT.getPoolTokens(poolId);
+    if (VAULT_REENTRANCY_LOCK.isLocked()) revert PriceDuringLiquidityEvent();
+    uint256 rate = _twapRate(asset, TWAP_WINDOW);
+    return rate;
 }
// Sturdy side
+    function setUserUseReserveAsCollateral(address asset, bool use) external nonReentrant {
+        _requireNotInRebalance(msg.sender);
```

## Invariant that would have caught it

> A user's health factor, evaluated with a price read outside any liquidity event, must be non-increasing across any single transaction in which the user changes which assets count as collateral.

Expressed as a test, that invariant fails on block `17460609` and passes on the fixed code.

## Verified run on this machine

`forge test --contracts src/test/2023-06/Sturdy_exp.sol` on this machine: `[PASS] testExploit()` (block 17460609). The trace shows the oracle price printed three times — before, inside `receive()`, and after the exit — with the in-callback value inflated, and the position liquidated at ~236 WETH against 233 BPT of collateral.

## Common wrong answers and what they miss

- **"Classic reentrancy: the protocol's state is modified twice"** — Sturdy's own state is not re-entered; the attacked state belongs to Balancer, and the loss comes through the oracle, not through a double withdrawal.
- **"Flash loan attack on Balancer"** — The flash loan is capacity; the lever is the mid-exit price.
- **"The LP token should not be collateral"** — True but unfixable-in-place: the same bug exists with any LP whose price is read live.
