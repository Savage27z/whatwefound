# Answer — Exercise 05

**Deposit 1 WBTC into two positions, transfer 50 WBTC straight to the pool to inflate the share price with only 2 shares outstanding, then withdraw using an amount that converts to zero shares — the pool pays out underlying while burning nothing.**

## Ground truth

|  |  |
|---|---|
| DeFiHackLabs PoC | `src/test/2023-10/WiseLending_exp.sol` |
| Fork | Ethereum mainnet, block `18342120` |
| Exploit tx | `0x7ac4a98599596adbf12fffa2bd23e2a2d2ac7e8989b6ea043fcc412a29126555` |
| Verdict in this curriculum | PASS |

## Root cause

With two shares outstanding, `pseudoTotalPool(WBTC)` is the pool's *balance*, not an internal ledger, so a direct ERC-20 transfer of ~50 WBTC multiplies the price of a share by ~25 without minting any share. `withdrawExactAmount` then converts the requested amount into shares via `(pseudoTotalPool - 1) / totalDepositShares`; for a large request this division truncates to 0 or to a value far too small, so the position pays out underlying while surrendering almost no share. Looping that withdrawal drains the donation and then the market.

**The wrong guard / variable, named precisely.** The wrong quantity is `totalDepositShares` as the denominator for the share conversion combined with `pseudoTotalPool` being derived from `token.balanceOf(address(this))`. The missing check is `sharesToBurn > 0` (and rounding *up* on withdrawal), plus the absence of any virtual share/asset offset that makes a donation economically meaningless.

## Call sequence

1. Flash-borrow 50 WBTC.
2. Mint two positions (one for the attacker, one for a helper contract).
3. Deposit exactly 1 WBTC into each position — the market now has 2 WBTC and 2 shares.
4. Transfer ~50 WBTC directly to the pool address (no deposit call): the share price jumps ~25× while the share count stays 2.
5. From the borrower position, borrow across every market (`wstETH`, `WETH`, `aEthWETH`, `DAI`, `sDAI`, `aEthDAI`, `aEthUSDC`, `aEthUSDT`, `USDC`).
6. From the helper position, repeatedly `withdrawExactAmount(positionID, WBTC, (pseudoTotalPool-1)/totalDepositShares)`: each call pays WBTC while burning a rounded-down (often zero) share, so the loop drains the donation and the original deposit.
7. Repay the flash loan out of the proceeds and keep the rest.

## Why the existing guard misses it

The pool's accounting is internally consistent — it uses `balanceOf` for the pool total (honest for a plain ERC-20) and divides by the share count. Both choices are individually reasonable and both are standard in lending forks. The failure is that a donation is indistinguishable from interest, and that a truncated share conversion is allowed to be non-zero in effect but zero in accounting.

## Fix (minimal, in the protocol's own style)

Use virtual shares/assets (ERC-4626 offset), round share conversions against the withdrawer, and reject zero-share withdrawals.

```diff
-    uint256 shares = (pseudoTotalPool - 1) / totalDepositShares;
+    uint256 shares = Math.ceilDiv(amount * (totalDepositShares + VIRTUAL_SHARES),
+                                (pseudoTotalPool + VIRTUAL_ASSETS));
+    if (shares == 0) revert ZeroShares();
+    if (shares > positionShares) revert InsufficientShares();
     positionShares -= shares;
     totalDepositShares -= shares;
     IERC20(token).safeTransfer(msg.sender, amount);
// and: keep an internal `totalDeposits` ledger instead of reading balanceOf() so donations cannot move the price
```

## Invariant that would have caught it

> `totalDepositShares * sharePrice <= sum of internally-tracked deposits` at all times, and every withdrawal burns at least one share. A direct ERC-20 transfer to the pool must have no effect on any account's redeemable value.

Expressed as a test, that invariant fails on block `18342120` and passes on the fixed code.

## Verified run on this machine

`forge test --contracts src/test/2023-10/WiseLending_exp.sol` on this machine: `[PASS] testExploit()`. The test prints the attacker's final balances, reproduced in the delta table above (33.5387 wstETH, 98.9697 aEthWETH, 200.0943 DAI, 16,161.48 sDAI, 1,302.84 aEthDAI, 5,108.839054 aEthUSDC, 26,082.605241 aEthUSDT, 50,000,000 USDC base units).

## Common wrong answers and what they miss

- **"First-depositor attack on an empty market"** — The market is not empty and the attacker is not first; the lever is a donation against a tiny share count, which every market is exposed to.
- **"The attacker manipulated the oracle"** — No oracle is involved; all prices are the tokens' real values.
- **"Reentrancy through ERC-721 minting"** — No callback is made during the drain; the harness merely holds the position NFTs.
