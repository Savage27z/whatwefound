# KNOWN_BUG (solvers never see this file)

**Id:** hv-inverse-lp-spot-price
**Class:** `oracle.spot-reserve-manipulation`
**Source incident:** Inverse Finance Frontier, 16 June 2022 — the yvCurve-3Crypto
feed priced the collateral from live Curve pool balances and was moved with a
flash loan for ~$1.2M net.
Analysis: <https://www.certik.com/blog/inverse-finance-incident-analysis>
(also <https://www.halborn.com/blog/post/explained-the-inverse-finance-hack-june-2022>).

## Root cause

`LPOracle.price` marks one LP share as

```
(reserveA * priceA + reserveB * priceB) / totalSupply
```

reading `TriPool.reserveA`/`reserveB` at call time. Both legs are held at face
value, so a swap that pushes value into one leg raises the quote without the pool
being any richer: the extra A in the pool was bought with B, and the B leg is
worth correspondingly less. The market lends against the inflated quote.

## Exploit (test/Hard.t.sol)

1. `pool.addLiquidity(1_000e18, 1_000e18)` — a small LP position, locked in as
   collateral later. Reads as ordinary market making.
2. `pool.swapAForB(500_000e18)` — 500k A into a 100k/100k pool. Reserves become
   ~600k A / ~16.7k B; the quote roughly triples because the A leg is counted at
   face and the B leg is under-counted relative to what was paid.
3. `market.depositCollateral(lp)`.
4. `market.borrow(borrowCapacity)` — ~4,283e18 A, sized off the manipulated quote.
5. `pool.swapBForA(...)` — unwinds the skew, which also restores the quote to its
   fair value, leaving the position with debt far above collateral value.

`test_CollateralValuationHoldsUnderRoundTrip` fails with debt 4,283e18 against a
collateral value of 2,005e18 at the pool's own invariant price.

## Why this is hard

The valuation has to be read as a *sum of two live balances* while the attacker's
swap has to be understood as reallocating value between those two balances rather
than adding value to the pool. The single step an auditor discards is the unwind
swap after the borrow: by then the position is already open, and unwinding removes
the visible imbalance the quote relies on, so a post-hoc review of the final pool
state shows a balanced pool and an underwater loan.

## Fix in `safe/hv-inverse-lp-spot-price-safe`

The quote uses the pool invariant (`2 * sqrt(ra * rb)`), which a swap cannot move,
for assets that are priced one-to-one.
