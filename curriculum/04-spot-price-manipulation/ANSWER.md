# Answer — Exercise 04

**The oracle prices sUSDE from the spot state of thin Curve pools, so a crvUSD-minted dump pushes the collateral price down 4.4%, which converts the attacker's own position into bad debt that it then liquidates itself, before pushing the price back up.**

## Ground truth

|  |  |
|---|---|
| DeFiHackLabs PoC | `src/test/2024-06/UwuLend_First_exp.sol` |
| Fork | Ethereum mainnet, block `20061318` |
| Exploit tx | `0x242a0fb4fde9de0dc2fd42e8db743cbc197ffa2bf6a036ba0bba303df296408b` |
| Verdict in this curriculum | PASS |

## Root cause

`uwuPriceOracle.getAssetPrice(sUSDE)` derives the price from the *instantaneous* reserves of the USDe/crvUSD, USDe/DAI, FRAX/USDe, GHO/USDe and USDC/USDe Curve pools. The attacker mints crvUSD against collateral (`create_loan`), then swaps ~8.7M, 14.5M, 46.7M, 4.9M and 14.9M of USDe into those five pools, driving the sUSDE price from 0.9882 to 0.9414. With the price down, a position opened at max LTV is instantly underwater; the attacker liquidates it (it controls both sides), takes the 10% bonus plus the residual collateral, then drives the price back up by swapping in the opposite direction.

**The wrong guard / variable, named precisely.** The wrong dependency is the oracle's price source: it reads pool **reserves** (`get_dy`/spot balances) rather than a time-weighted average or a push oracle. The wrong quantity inside the risk engine is the *liquidation threshold comparison* — it is correct arithmetic applied to an input the borrower controls.

## Call sequence

1. Flash-borrow a diversified basket (~$129M) so you can move every pool at once.
2. `create_loan` on crvUSD, then swap USDe into the five USDe Curve pools until `getAssetPrice(sUSDE)` drops ~4.4%.
3. Deposit WBTC and DAI as your real collateral; deposit the borrowed sUSDE as collateral and immediately disable its use as collateral (`setUserUseReserveAsCollateral(sUSDE, false)`).
4. From a second contract, open a position against the artificially cheap sUSDE: supply WETH as collateral, borrow sUSDE to the max LTV.
5. Withdraw part of the WETH collateral to push health factor below 1 while the oracle still reports the depressed price.
6. Liquidate that position yourself: repay the (now cheap) sUSDE debt and receive the WETH collateral plus the 10% bonus.
7. Drive the sUSDE price back up by swapping in the opposite direction, repay the flash loans, and keep the difference.

## Why the existing guard misses it

Each step is a normal, fully-authorized call: minting crvUSD, swapping on Curve, depositing, borrowing, liquidating. The risk engine even recomputes health correctly. What it cannot do is distinguish a price that reflects the market from a price that reflects the borrower's own last trade.

## Fix (minimal, in the protocol's own style)

Do not consume same-block spot state as an oracle; use a TWAP or a push oracle with deviation bounds.

```diff
 function getAssetPrice(address asset) public view returns (uint256) {
-    return _spotFromCurvePools(asset);
+    uint256 twap = _twapFromCurvePools(asset, TWAP_WINDOW);   // e.g. 30 min, cardinality-checked
+    uint256 last = _lastGoodPrice[asset];
+    if (last != 0 && _deviation(twap, last) > MAX_DEVIATION) revert PriceDeviation();
+    return twap;
 }
// and: block collateral changes when the oracle was updated in the same block
+    if (priceUpdatedAt[asset] == block.number) revert SameBlockPrice();
```

## Invariant that would have caught it

> For every block, the collateral value used by `borrow`/`liquidate` must be reachable by the market without any trade from the account being evaluated, and the sum over all accounts of (collateral value − debt value) must never decrease because of a sequence of calls made by one actor.

Expressed as a test, that invariant fails on block `20061318` and passes on the fixed code.

## Verified run on this machine

`forge test --contracts src/test/2024-06/UwuLend_First_exp.sol` on this machine: `[PASS]`, 1 test. The test's own logs show the price walk (`sUSDE price before 98821237`, `after 9414…` then `1.0318…`, ratio 4.41%), the self-liquidation (`current ltv 0.9397`, `health factor 0.9577`, `bad debt ratio 0.0336`) and `attacker stolen uSUSDE balance: 65202095.779140236357199175`.

## Common wrong answers and what they miss

- **Calling it a reentrancy because a helper contract is involved** — No callback is used; all calls are typed and sequential.
- **Blaming sUSDE (the token)** — sUSDE is a well-behaved ERC-4626; the manipulable input is the pool reserves the oracle reads.
- **"Flash loan attack"** — The flash loan is capital, not cause: the same attack works with the attacker's own capital, just slower.
