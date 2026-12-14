# Known bug (hidden from solvers)

Class: logic.integer-overflow

Defect: inside an `unchecked` block, `amount = cnt * value`. With cnt=2 and
value=2^255 the product wraps to 0, so the balance guard passes and each
receiver is credited 2^255 tokens that were never debited.
