# Known bug (hidden from solvers)

Class: access.delegatecall-injection

Defect: `execute(target, data)` performs `target.delegatecall(data)` with a
fully caller-controlled target and no authentication or whitelist. An attacker
passes a contract whose function transfers `address(this).balance` (the
protocol's balance, because of delegatecall context) to the caller.
