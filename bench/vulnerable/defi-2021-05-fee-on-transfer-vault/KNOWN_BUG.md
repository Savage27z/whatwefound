# Known bug (hidden from solvers)

Class: logic.accounting-error

Defect: `deposit()` increments `totalAssets` and `shares` by the requested
`amt`, not by the amount actually received. With a 1% fee-on-transfer token the
vault holds 99 per 100 credited, so `totalAssets > balanceOf(vault)` and the
vault becomes insolvent.
