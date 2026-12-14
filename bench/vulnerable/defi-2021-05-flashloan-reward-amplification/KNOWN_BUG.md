# Known bug (hidden from solvers)

Class: flashloan.capital-amplification

Defect: `harvest()` pays `balance[msg.sender]` rewards immediately with no
time weighting or lock. A flash loan can deposit a large balance, harvest, and
withdraw in one transaction, extracting rewards for capital held for zero time.
