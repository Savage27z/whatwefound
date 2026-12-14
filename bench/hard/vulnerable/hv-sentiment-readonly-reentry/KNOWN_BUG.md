# KNOWN_BUG (solvers never see this file)

**Id:** hv-sentiment-readonly-reentry
**Class:** `reentrancy.read-only`
**Source incident:** Sentiment, 4 April 2023 — a `view` oracle call was re-entered
from the ETH leg of a Balancer `exitPool`, pricing BPT on a half-updated pool
(~$1M).
Post-mortem: <https://hackmd.io/@sentimentxyz/SJCySo1z2>
(also <https://www.halborn.com/blog/post/explained-the-sentiment-hack-march-2023>).

## Root cause

`StablePool.exit` burns the LP shares and pays the ETH leg with a low-level call
before it writes the new reserve balances:

```solidity
balanceOf[msg.sender] -= amount;
totalSupply -= amount;

(bool ok,) = msg.sender.call{value: ethOut}("");   // window
...
reserveEth = address(this).balance;
```

`BPTOracle.price()` returns `pool.getRate()` = `(reserveEth + reserveToken) /
totalSupply`. During the callback the denominator has already dropped by the
exited LP while the numerator still counts the tokens that are leaving, so the
quote is inflated by the ratio of pre-exit to post-exit supply. The pool's
reentrancy lock cannot help: the oracle path is a `view` call into a different
contract.

## Exploit (test/Hard.t.sol)

1. `pool.join{value: 100e18}(100e18)` — a 100e18 LP position, deposited as
   collateral in the market.
2. `pool.join{value: 9_000e18}(9_000e18)` — a large position whose exit will drive
   the window.
3. `pool.exit(9_000e18)` — burns the 9,000e18 of LP, then sends 9,000e18 ETH to
   the test contract.
4. From `receive()`, `market.borrow(market.borrowCapacity(self))` — the oracle now
   reports 20 per LP instead of 2, so the 100e18 collateral borrows 1,285e18 of
   stablecoin.
5. The exit completes and the quote returns to 2, leaving 1,285e18 of debt against
   200e18 of collateral.

`test_PositionStaysCoveredAcrossExit` fails on that solvency check.

## Why this is hard

The pricing function is correct in isolation, the pool's guard is real, and the
re-entry happens through a `view` call in a *different* contract, so there is no
state-changing function for a guard to cover. Finding it requires holding the
oracle's formula and the pool's write ordering at the same time and noticing that
`totalSupply` is updated first. The step an auditor discards is the large join in
step 2, which is classified as normal liquidity provision and is what makes the
supply ratio swing.

## Fix in `safe/hv-sentiment-readonly-reentry-safe`

`exit` debits `reserveEth`/`reserveToken` before the ETH call, so the quote is
already at its post-exit value when the callback runs.
