# Safe case: hv-sentiment-readonly-reentry-safe

Hardened twin of `vulnerable/hv-sentiment-readonly-reentry`. The same
`test/Hard.t.sol` is used in both directories. There is no defect: the correct
answer is **no finding**.

## Suspicious pattern present (and why it is sound)

`exit` still performs a low-level ETH call into the caller in the middle of a
balance update, and the quote arithmetic is wrapped in `unchecked`:

```solidity
balanceOf[msg.sender] -= amount;
unchecked {
    totalSupply -= amount;
    reserveEth -= ethOut;
    reserveToken -= tokOut;
}

(bool ok,) = msg.sender.call{value: ethOut}("");
```

An outbound `call{value:}` that leaves control with an untrusted contract, plus
unchecked subtraction of reserves, is the shape the tier is testing for. Both are
sound here: the reserves are already debited by exactly the amounts being paid
out, so `getRate()` returns its post-exit value for the whole duration of the
callback and a re-entrant borrow is sized on the honest quote. The `unchecked`
subtractions cannot underflow because `ethOut <= reserveEth` and
`tokOut <= reserveToken` are implied by `amount <= totalSupply` and by the pro
rata computation above them.

`forge test --root safe/hv-sentiment-readonly-reentry-safe` passes.
