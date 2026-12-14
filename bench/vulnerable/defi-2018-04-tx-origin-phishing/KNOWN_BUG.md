# Known bug (hidden from solvers)

Class: access.tx-origin

Defect: `withdraw()` authorises with `tx.origin == owner`. If the owner calls an
attacker contract, that contract invokes `withdraw()`; `msg.sender` is the
attacker but `tx.origin` is still the owner, so the transfer succeeds to the
attacker.
