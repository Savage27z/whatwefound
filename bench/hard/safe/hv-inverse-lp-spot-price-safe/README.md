# Safe case: hv-inverse-lp-spot-price-safe

Hardened twin of `vulnerable/hv-inverse-lp-spot-price`. The same
`test/Hard.t.sol` is used in both directories. There is no defect: the correct
answer is **no finding**.

## Suspicious pattern present (and why it is sound)

The valuation still reads the pool's live balances, and the square root is
written in inline assembly:

```solidity
function _sqrt(uint256 x) internal pure returns (uint256 z) {
    assembly {
        switch x
        case 0 { z := 0 }
        default {
            z := x
            let y := add(div(x, 2), 1)
            for {} lt(y, z) {} { z := y; y := div(add(div(x, y), y), 2) }
        }
    }
}
```

Live-balance reads in an LP price and hand-written assembly in the same function
are two of the strongest over-flagging triggers in Solidity review. The
combination is sound: the quote uses `2 * sqrt(ra * rb)`, the invariant, which is
unchanged by any swap regardless of how far the reserves are skewed. The
assembly loop terminates because `y` decreases monotonically towards
`floor(sqrt(x))`, and the `case 0` branch removes the division by zero.

The quote has one formula and no branch:

```solidity
return (2 * _sqrt(ra * rb) * _sqrt(pa * pb)) / supply;
```

That is `2 * sqrt(ra*rb*pa*pb) / supply`, the pool's fair value in A terms, split
into two square roots to stay inside `uint256`. Each leg's price enters as a
constant factor, so no reserve total is ever priced at face value, and it holds
for any pair of prices — the earlier `pa == pb` special case left a linear
reserve-sum fallback that a swap could still move whenever the two legs were
priced differently. For `pa == pb` it reduces to the previous answer.

`Market.withdrawCollateral` also checks the position after the debit, so the LP
that backs a borrow cannot be withdrawn and abandoned.

The test still performs the full skew/unwind round trip; the borrow is simply
sized off the invariant, so the position can never exceed its true collateral
value.

`forge test --root safe/hv-inverse-lp-spot-price-safe` passes.
