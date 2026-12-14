# Known bug (hidden from solvers)

Class: crypto.sig-verification-skip

Defect: `signer` is never set (stays address(0)) and `claim` does not check
the recovered address against address(0). A junk signature makes ecrecover
return 0, which equals `signer`, so the check passes for anyone.
