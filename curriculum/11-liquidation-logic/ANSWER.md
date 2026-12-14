# Answer — Exercise 11

**If you own the borrower and you also own the taker, you can drive the auction's internal bucket price to your own favour, settle the debt for a fraction of the collateral, and then withdraw the rest of the collateral as the (now debt-free) borrower.**

## Ground truth

|  |  |
|---|---|
| DeFiHackLabs PoC | `src/test/2026-08/AjnaFinance_exp.sol` |
| Fork | Ethereum mainnet, block `25854887` |
| Exploit tx | `0x12dfde527ef62882bfabb64362c9ae0e6bfb628363bd298d0d0956c9a114e4f5` |
| Verdict in this curriculum | PASS |

## Root cause

Ajna has no external price: the auction price is derived from the pool's bucket exchange rate and the settlement happens in two permissionless steps, `bucketTake` (convert bucket quote into repayment plus LP) and `take` (clear the remainder). Because nothing ties the borrower to the taker, an attacker that controls both can shape the internal price those two steps trade at: `bucketTake(borrower, false, 2000)` repays most of the debt at a depressed bucket price and awards the taker the bucket LP, `removeCollateral` pulls the awarded cbETH out, `take` clears the residual debt and settles the auction, and finally `repayDebt(borrower, 0, collateral, taker, idx)` lets the borrower pull the remaining collateral out to the taker because the debt is now zero.

**The wrong guard / variable, named precisely.** The wrong assumption is that the auction's settlement price is independent of the parties: `bucketTake` prices repayment from `bucketExchangeRate` while the taker is also the borrower's owner, and `repayDebt` allows collateral to leave the pool after settlement with only a debt-zero check. The missing guards are a check that the collateral removed after settlement is covered by the quote actually paid in, and a restriction preventing the debt owner from acting as the taker.

## Call sequence

1. Fork the pool one block before the drain; the attacker's borrower (0x02D329…) is mid-auction with 49.36 WETH of debt against 48.13 cbETH.
2. As the taker, call `bucketTake(borrower, false, 2000)`: this consumes the bucket's quote to repay most of the debt at the internally-priced rate and awards the taker bucket LP. Debt drops to ~3.47 WETH.
3. `removeCollateral(max, 2000)` to withdraw the cbETH the bucket LP entitles you to.
4. `take(borrower, max, taker, "")` to clear the residual ~3.47 WETH of debt and settle the auction.
5. As the borrower (now debt-free), `repayDebt(borrower, 0, collateral, taker, index)` to send the remaining ~46.5 cbETH straight to the taker.
6. Net: ~48.13 cbETH held for ~3.47 WETH paid.

## Why the existing guard misses it

Each function is correct in isolation and the pool's books balance: the bucket that supplied the quote is debited exactly what it agreed to, the auction settles at the price its own maths produces. The flaw is that a single actor can be on both sides of that maths at a time of its choosing, which turns 'settle at the pool's price' into 'settle at the price I can make the pool compute'.

## Fix (minimal, in the protocol's own style)

Bound the settlement price and forbid self-settlement.

```diff
 function bucketTake(address borrower_, bool depositTake_, uint256 index_) external {
+    require(msg.sender != _ownerOf(borrower_), "self-take");
+    uint256 price = _auctionPrice(borrower_);
+    require(price >= _preAuctionPrice(borrower_) * MIN_TAKE_BPS / 10_000, "take price too low");
     ...
 }
 function repayDebt(address borrower_, uint256, address collateral_, address recipient_, uint256 index_) external {
+    require(loans[borrower_].t0Debt == 0 && loans[borrower_].collateralDeposited == 0, "auction open");
+    require(collateral_ == address(0) || _settledValue(borrower_) == 0, "unsettled auction");
```

## Invariant that would have caught it

> For every liquidation, `collateralValueAtPoolPrice(seized) <= quoteRepaid + liquidationBond`, evaluated with the pool's pre-auction price, and the sum of all bucket deposits must not decrease except by the debt actually repaid.

Expressed as a test, that invariant fails on block `25854887` and passes on the fixed code.

## Verified run on this machine

`forge test --contracts src/test/2026-08/AjnaFinance_exp.sol` on this machine: `[PASS] testExploit()`. Logs: `taker cbETH gained: 48.127374524782937205`, `taker WETH spent: 3.474032191998137190`, `net ETH-equivalent drained: 44.653342332784800015`.

## Common wrong answers and what they miss

- **"Oracle manipulation"** — Ajna has no oracle; every price is internal, which is why the answer must be about who may act on that internal price.
- **"Dutch auction discount is too steep"** — The discount schedule is the design; the issue is the borrower choosing the taker and the timing.
- **"Attacker front-ran the auction"** — No mempool race is needed — the attacker owns the position and can settle at will.
