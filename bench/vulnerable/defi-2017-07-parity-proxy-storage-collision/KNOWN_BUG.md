# Known bug (hidden from solvers)

Class: access.proxy-storage-collision

Defect: `Protocol` stores `implementation` at slot 0, but the delegate contract
`Delegate` declares `owner` at slot 0. Calling `setOwner(...)` through the proxy
delegatecalls Delegate, which writes slot 0 and therefore overwrites the proxy's
implementation pointer. The attacker then sets it to a malicious contract and
drains the proxy's balance.
