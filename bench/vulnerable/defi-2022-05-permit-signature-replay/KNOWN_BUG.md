# Known bug (hidden from solvers)

Class: access.signature-replay

Defect: `transferWithSig` verifies a signature over (from,to,value,deadline)
with no nonce and no used-digest record. The same signature can be re-submitted
indefinitely, each time moving `value` from `from` again.
