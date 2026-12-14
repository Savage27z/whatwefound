# Answer — Exercise 10

**`flash()` sends the wrapper's BARL out and validates repayment by looking at its balance after the callback — but the callback can call `bond()`, which returns the BARL *and* mints new wBARL shares, so the same tokens both clear the loan and buy ownership. Twenty rounds compound it.**

## Ground truth

|  |  |
|---|---|
| DeFiHackLabs PoC | `src/test/2024-01/BarleyFinance_exp.sol` |
| Fork | Ethereum mainnet, block `19106654` |
| Exploit tx | `0x995e880635f4a7462a420a58527023f946710167ea4c6c093d7d193062a33b01` |
| Verdict in this curriculum | PASS |

## Root cause

The flash facility transfers the underlying to the caller and, after invoking the caller's callback, checks that its own token balance is at least what it was. The callback is free to call `bond()`, which accepts the underlying back and mints wrapper shares priced off the wrapper's current backing. Both effects consume the same tokens: the repayment check sees a restored balance, and the share ledger records a new claim. Repeating the pair of operations 20 times multiplies the attacker's share claim while the wrapper's backing never grows; `debond(100%)` then converts those manufactured shares into BARL, which is swapped for WETH.

**The wrong guard / variable, named precisely.** The wrong ordering is 'measure the wrapper's balance, then run an external callback, then trust the balance'. The concrete missing piece is a reentrancy guard plus an internal accounting variable for the outstanding flash loan (`flashLoanOutstanding`), so that `bond` during the callback cannot be netted against the repayment; and the share price must be computed from internally tracked backing, not `token.balanceOf(address(this))`.

## Call sequence

1. Approve 10 DAI to `wBARL` (the flash facility charges a small fee in DAI).
2. Call `wBARL.flash(address(this), BARL, BARL.balanceOf(wBARL), "")` — the whole underlying leaves the wrapper.
3. In `callback()`, approve and `bond(address(BARL), balance)` with the borrowed BARL: the wrapper takes the BARL back and mints wBARL shares to the attacker.
4. The flash returns, sees its BARL balance restored, and considers itself repaid.
5. Repeat 20 times — each round mints shares without adding backing.
6. `debond(allShares, [BARL], [100])` to redeem, then swap BARL → DAI → WETH on Uniswap V3.

## Why the existing guard misses it

The repayment check is exact and necessary; the wrapper is not double-spending in the EVM sense. The flaw is that the check is performed against a balance that a *different* protocol function (`bond`) is allowed to restore as a side effect of granting ownership. Balance-as-truth plus a callback equals an accounting collapse.

## Fix (minimal, in the protocol's own style)

Guard the callback and settle the flash loan through internal accounting before any other function can run.

```diff
+    bool private _inFlash;
     function flash(address recipient, address token, uint256 amount, bytes calldata data) external {
+        require(!_inFlash, "reentrant");
+        _inFlash = true;
+        uint256 expected = IERC20(token).balanceOf(address(this));
         IERC20(token).safeTransfer(recipient, amount);
         IFlashBorrower(recipient).callback(data);
-        require(IERC20(token).balanceOf(address(this)) >= expected, "not repaid");
+        require(IERC20(token).balanceOf(address(this)) >= expected, "not repaid");
+        _inFlash = false;
     }
+    function bond(address token, uint256 amount) external {
+        require(!_inFlash, "no bond during flash");
```

## Invariant that would have caught it

> `IERC20(underlying).balanceOf(wBARL) >= totalShares` at the end of every transaction, and during a flash loan the wrapper's outstanding loan is tracked explicitly so that no other entry point can satisfy it.

Expressed as a test, that invariant fails on block `19106654` and passes on the fixed code.

## Verified run on this machine

`forge test --contracts src/test/2024-01/BarleyFinance_exp.sol` on this machine: `[PASS] testExploit()`, with `Exploiter WETH balance before attack: 0.000000000000000000` → `Exploiter WETH balance after attack: 52.133956080457251524` from 200 DAI of starting capital.

## Common wrong answers and what they miss

- **"Reentrancy: the attacker calls `flash` again inside the callback"** — There is no nested flash; the callback calls `bond`, a different function. Naming 'reentrancy' without the cross-function accounting effect does not yield a fix.
- **"The flash fee is too low"** — The fee is paid in DAI each round and is irrelevant; the profit is manufactured shares.
- **"Price manipulation of BARL on Uniswap"** — The Uniswap swap is the exit, executed after the value has already been created inside the wrapper.
