# Known bug (hidden from solvers)

Class: access.missing-modifier

Defect: `withdrawAll()` transfers the whole contract balance to `msg.sender`
with no owner/role check. Any account can drain it.
