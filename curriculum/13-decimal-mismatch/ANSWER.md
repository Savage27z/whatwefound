# Answer — Exercise 13

**`quote(WETH, 0.04e18, cbBTC)` returns a number scaled like USDC (6 decimals), and `swap()` transfers that integer as cbBTC base units (8 decimals) — a 100× overpay financed by the wrapper's own cbBTC.**

## Ground truth

|  |  |
|---|---|
| DeFiHackLabs PoC | `src/test/2026-04/KipseliPropAMM_exp.sol` |
| Fork | Base, block `45008654` |
| Exploit tx | `0x96edeeb3d49d7a54c60d227bedce5bf64df5d52effd9fd80334175a9553db3bb` |
| Verdict in this curriculum | PASS |

## Root cause

The wrapper's quote routine normalises the output into a hard-coded scale (the USDC 6-decimal convention used elsewhere in the codebase) and the swap routine transfers the returned integer directly as the output token's base units. cbBTC has 8 decimals, so a quote of ~92 USDC-scale units is paid as ~92 cbBTC base units — ≈0.926 cbBTC — for a 0.04 ETH input. The `minOutAmount` of 1 provides no protection because the attacker wants the overpay.

**The wrong guard / variable, named precisely.** The wrong operation is the missing `10**(decimalsOut - QUOTE_DECIMALS)` normalisation between `quote()` and `swap()` (or, equivalently, `quote()` returning a value in the wrong token's scale). The wrong constant is the hard-coded 6-decimal assumption; the token that breaks it is whichever output token is not 6 or 18 decimals.

## Call sequence

1. Wrap 0.04 ETH into WETH.
2. Call `quote(WETH, 0.04e18, cbBTC)` — returns ≈92 (a USDC-scale figure), i.e. 9.2e7 in raw units.
3. Call `swap(WETH, 0.04e18, cbBTC, minOutAmount = 1, recipient)`.
4. The wrapper pays out the quoted integer as cbBTC base units, transferring ≈0.926 cbBTC from its own liquidity.
5. Forward the cbBTC to your address and exit through any pool.

## Why the existing guard misses it

Both functions are individually plausible: `quote` returns 'an amount', `swap` transfers 'the amount'. Nothing in the code ties the amount's unit to the token's decimals, and the `minOutAmount` check cannot detect an overpay. The 100× factor is exactly the decimal delta, which any token with decimals ∉ {6, 18} will expose.

## Fix (minimal, in the protocol's own style)

Carry decimals through the quote and scale at the boundary; assert the payout against the token's own decimals.

```diff
 function quote(address tokenIn, uint256 amountIn, address tokenOut) external view returns (uint256) {
-    return _quoteInUsdcScale(tokenIn, amountIn, tokenOut);
+    uint256 raw = _quoteRaw(tokenIn, amountIn, tokenOut);           // in tokenOut base units
+    return raw;
 }
 function swap(address tokenIn, uint256 amountIn, address tokenOut, uint256 minOutAmount, address recipient) external {
+    uint256 expected = _quoteRaw(tokenIn, amountIn, tokenOut);
+    if (expected < minOutAmount) revert TooLittleOut();
-    IERC20(tokenOut).safeTransfer(recipient, quotedAmount);
+    IERC20(tokenOut).safeTransfer(recipient, expected);
```

## Invariant that would have caught it

> `quote(tIn, aIn, tOut) == balanceDeltaOfRecipientAfterSwap(tIn, aIn, tOut)` in `tOut` base units, for every token pair, and the payout can never exceed the quote.

Expressed as a test, that invariant fails on block `45008654` and passes on the fixed code.

## Verified run on this machine

`forge test --contracts src/test/2026-04/KipseliPropAMM_exp.sol --evm-version cancun` on this machine: `[PASS]`. Logs: `Attacker Before exploit cbBTC Balance: 0.00045757`, `cbBTC gained through decimal mismatch: 0.92610395`, `Attacker After exploit cbBTC Balance: 0.92656152`.

## Common wrong answers and what they miss

- **"Price manipulation of the cbBTC pool"** — No price moves: 0.04 ETH is worth ~0.0004 cbBTC before and after; the payout is a scaling error, not a price.
- **"Low liquidity in the AMM"** — Liquidity determines how much you can take, not the 100× ratio you take it at.
- **"Missing slippage protection"** — Setting `minOutAmount = 1` is the attacker's choice; the protocol must not be able to return 100× the quote.
