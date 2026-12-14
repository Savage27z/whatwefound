# Answer — Exercise 06

**`donateToReserves()` moves eTokens out of your account without re-checking your solvency, so you can donate most of your own collateral, become instantly liquidatable, and then liquidate yourself to collect the liquidation bonus on collateral that is still yours.**

## Ground truth

|  |  |
|---|---|
| DeFiHackLabs PoC | `src/test/2023-03/Euler_exp.sol` |
| Fork | Ethereum mainnet, block `16817995` |
| Exploit tx | `0xc310a0affe2169d1f6feec1c63dbc7f7c62a887fa48795d327d4d2da2d6b111d` |
| Verdict in this curriculum | PASS |

## Root cause

The lending module treats an account's collateral as its eToken balance and its debt as its dToken balance, and recomputes solvency (`checkLiquidity`) on every operation *except* `donateToReserves`. Donating burns the caller's eTokens into the protocol reserves, so the account's collateral drops while its debt is untouched — the account becomes liquidatable at a moment of the attacker's choosing. Because `liquidate` pays the liquidator a discount plus a bonus computed from `checkLiquidation` (`repay`, `yield`, `discount`, `conversionRate`), an account that donates most of its collateral and then liquidates itself converts 'healthy collateral' into 'discounted collateral plus a bonus' at the protocol's expense.

**The wrong guard / variable, named precisely.** The missing call is `checkLiquidity(msgSender, subAccountId)` inside `donateToReserves` (the same guard every other balance-changing function passes through). The wrong variable in the accounting is the account's `balanceOf(eToken)` used as collateral value: it is decremented by the donation while collateral *responsibility* is not, so the two ledgers drift apart without any check noticing.

## Call sequence

1. Flash-borrow 30M DAI from Aave v2.
2. `eDAI.deposit(0, 20M DAI)` — deposit two thirds of the funds as collateral.
3. `eDAI.mint(0, 200M DAI)` — borrow ten times the deposit (the eDAI contract mints eDAI to the account and dDAI debt).
4. `dDAI.repay(0, 10M DAI)`, then `eDAI.mint(0, 200M DAI)` again — build a large, healthy-looking position with a lot of eDAI collateral.
5. `eDAI.donateToReserves(0, 100M eDAI)`: the donation removes half the collateral from the account, pushing it from over-collateralized to underwater, with no liquidity check in between.
6. `Euler.liquidate(violator, DAI, DAI, repay, yield)` from a second contract you control: it repays the (smaller) debt and seizes the (large) eDAI collateral plus the liquidation discount, so you end up holding 310M eDAI and 259M dDAI of debt.
7. `eDAI.withdraw(0, ...)` to convert the eDAI back to DAI, repay the flash loan, and keep ≈8.88M DAI.

## Why the existing guard misses it

Every function validates its own inputs and the liquidation path prices the position exactly as designed: `checkLiquidation` returns a correct `repay`/`yield` pair for the state it sees. The flaw is that the state can be made liquidatable by the account owner at zero cost, and the account owner may also be the liquidator, so the protocol's liquidation bonus leaves the system.

## Fix (minimal, in the protocol's own style)

Re-check liquidity after any operation that reduces collateral, and forbid accounts from liquidating positions they control themselves.

```diff
 function donateToReserves(uint256 subAccountId, uint256 amount) external nonReentrant {
     (address underlying, AssetStorage storage assetStorage, address proxyAddr, address msgSender) = getContext();
-    // no liquidity check
+    checkLiquidity(msgSender, subAccountId);
     ...
+    // after the donation, the account must still be solvent
+    checkLiquidity(msgSender, subAccountId);
 }
// and in liquidate()
+    require(msg.sender != violator && !_sameOwner(msg.sender, violator), "self-liquidation");
```

## Invariant that would have caught it

> For every account, at the end of every external call, `collateralValue(account) >= debtValue(account) / liquidationThreshold`, unless the call was a liquidation of an account that was already unhealthy at the start of that call. Additionally, no account may be both violator and liquidator in one liquidation.

Expressed as a test, that invariant fails on block `16817995` and passes on the fixed code.

## Verified run on this machine

`forge test --contracts src/test/2023-03/Euler_exp.sol` on this machine: `[PASS] testExploit()` with `Attacker DAI balance after exploit: 8877507.348306697267428294` against a 30M flash loan.

## Common wrong answers and what they miss

- **"Integer overflow in the liquidation maths"** — No overflow: `checkLiquidation` computes the right numbers for the state it is given.
- **"The liquidation discount is too high"** — The discount is a feature; the missing piece is who may create and then exploit an unhealthy account.
- **"Donation attack on the share price"** — eToken exchange rates are not inflation-prone here; the donation is used to change *solvency*, not price.
