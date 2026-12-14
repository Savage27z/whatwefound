# Known bug (hidden from solvers)

Class: reentrancy.cei-violation

Defect: `withdraw()` performs the external Ether transfer to `msg.sender`
before setting `balances[msg.sender] = 0`. A contract recipient can re-enter
`withdraw()` from its `receive()` hook and be paid its balance again while the
stored balance is still non-zero.

Impact: total loss of the contract's Ether.

Fix: apply checks-effects-interactions (zero the balance before the call).
