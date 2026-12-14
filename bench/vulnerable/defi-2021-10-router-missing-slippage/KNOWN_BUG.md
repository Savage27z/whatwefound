# Known bug (hidden from solvers)

Class: logic.missing-slippage

Defect: `swapAToB` takes `minOut` but never compares `out` to it. After an
attacker moves the pool by selling A, the victim's swap executes at a worse
price and still succeeds, silently violating the user's slippage limit.
