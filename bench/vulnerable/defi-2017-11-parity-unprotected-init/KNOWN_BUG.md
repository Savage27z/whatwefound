# Known bug (hidden from solvers)

Class: access.unprotected-init

Defect: `initWallet()` is public and has no `require(!initialized)` guard, and
the constructor does not set `initialized`. Any account can call it to become
`owner`, then call `emergencyDrain()` (owner-only) to take the balance.
