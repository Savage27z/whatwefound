# Known bug (hidden from solvers)

Class: oracle.spot-reserve-manipulation

Defect: `price()` returns `rB*1e18/rA` from the live pair. A swap in the same
transaction moves the reserves and therefore the valuation. The attacker swaps
B into the pool to inflate the price of A, deposits A as collateral at the
inflated value, then borrows B against it.
