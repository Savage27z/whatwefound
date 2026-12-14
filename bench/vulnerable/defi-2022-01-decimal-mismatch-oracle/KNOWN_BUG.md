# Known bug (hidden from solvers)

Class: oracle.decimal-mismatch

Defect: `price()` multiplies the feed answer by a hardcoded 1e10, assuming 8
decimals, but the deployed feed returns 18-decimal answers. Collateral is
overvalued by 1e10x and the attacker can borrow the whole pool against dust.
