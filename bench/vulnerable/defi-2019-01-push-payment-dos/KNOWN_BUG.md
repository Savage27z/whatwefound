# Known bug (hidden from solvers)

Class: dos.griefing

Defect: `withdrawAll()` loops over all holders and calls `transfer`, which
reverts if any receiver rejects Ether. An attacker deposits 1 wei from a
contract whose `receive()` reverts, so the loop always reverts and nobody can
withdraw.
