# Known bug (hidden from solvers)

Class: crypto.merkle-forgery

Defect: the leaf is `keccak256(abi.encodePacked(account))` and does not commit
to `amount`, yet `claim` transfers the caller-supplied `amount`. Any valid
proof (even an empty one for a single-leaf tree) authorises an arbitrary
amount, draining the distributor.
