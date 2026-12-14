# Known bug (hidden from solvers)

Class: oracle.stale-price

Defect: `price()` reads `latestRoundData()` but never checks `updatedAt`
against a heartbeat. A price from long ago is accepted as current, so the
attacker can borrow against a stale, higher valuation.
