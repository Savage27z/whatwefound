# logic.missing-slippage

**When to look for this:** any function that trades at a market-determined rate — `swap`, `addLiquidity`, `removeLiquidity`, `depositIntoStrategy`, `liquidate`, a cross-chain message whose destination leg swaps — and the code accepts `amountOutMin == 0`, has no `minShares`/`minAmountOut` parameter at all, or derives the minimum from a value the caller controls.

## Shape of the bug

The protocol executes a trade at whatever price the pool gives at execution time, with no lower bound the caller committed to off-chain. A searcher sandwiches the transaction: buys the asset before it (pushing the price the victim receives down), lets the victim trade, then sells back. The victim's loss is the searcher's profit; the protocol is only the vehicle. Variants: (a) `minAmountOut` computed *inside* the same transaction from the current reserves (`amountOutMin = getAmountsOut(amountIn)`), which is always satisfied by definition; (b) `deadline = type(uint256).max` so a stale transaction can be held and executed later; (c) the router takes a `path` from the caller with the last hop being an arbitrary token, so a crafted path routes through an attacker pool (also `reentrancy.callback-hook` bait); (d) a vault's `withdraw` that redeems shares without a `minAssets`, so the strategy's slippage is borne by the withdrawing user; (e) a bridge destination leg with no `minOut` in the message, executed by a relayer.

## Where it lives

- Routers/aggregators: `swap*`, `execute`, `multicall` (each leg needs its own bound)
- Vaults: `deposit`→`strategy.deposit`→AMM swap; `withdraw`→`strategy.withdraw`→swap
- Liquidators that swap seized collateral (`liquidationCall` + swap in one tx)
- Cross-chain: `sendMessage(amount, minOutDestination)` missing on the destination executor
- NFT/AMM aggregation where the recipient of the output is the user but the bound is the protocol's

## Smell list

1. `amountOutMin` / `minAmountOut` / `minShares` / `minReceived` parameter set to `0` at any internal call site (grep the internal call, not just the ABI).
2. No such parameter in the function signature at all, while a swap happens inside.
3. `deadline` hard-coded to `block.timestamp` (useless) or `type(uint256).max`.
4. `amountOutMin` derived from `getAmountsOut`/`quote` in the same call — self-referential bound.
5. Vault `withdraw`/`redeem` without `minAssets`, while `totalAssets` includes the strategy's position.
6. `swapData`/`path` fully caller-supplied with no token allowlist.
7. Batch/multicall executor that takes per-call `minOut` but applies it to the aggregate only.
8. Cross-chain payload struct without a slippage field for the destination swap.

## Grep / search strings

```bash
rg -n --glob '*.sol' 'amountOutMin|minAmountOut|minOut|minReceived|minShares|minAssets|slippage'
rg -n --glob '*.sol' '(amountOutMin|minOut|minAmountOut)\s*[=:]\s*0'
rg -n --glob '*.sol' 'deadline\s*[=:]\s*(block\.timestamp|type\(uint256\)\.max)'
rg -n --glob '*.sol' 'getAmountsOut|quote\(' # self-referential bound check
rg -n --glob '*.sol' 'function (swap|swapExact\w+|addLiquidity|removeLiquidity|exactInput\w*)\('
rg -n --glob '*.sol' 'function withdraw\(|function redeem\('
```

## Invariants to break

1. `assert(actualOut >= committedMinOut)` for every swap path — prove it by making a *second* actor move the pool 20% before the call and asserting the call reverts.
2. `assert(victimLoss <= fee)` under a simulated sandwich (buy → victim swap → sell); a positive victim loss with zero committed bound is the bug.
3. `assert(redeemReturns >= previewRedeem(x) * (1 - tolerance))` for a vault withdrawal executed after a large pool move.
4. `assert(tx.origin-agnostic)` — the transaction must revert if executed more than `MAX_DELAY` after signing (test with `vm.warp`).

## Attack recipe

1. Watch the mempool for the victim's swap/deposit (identify by selector and the target pool).
2. Compute the optimal front-run size: enough to move the price by the victim's tolerance (∞ if none), limited by the pool depth and by what the victim's trade will return you.
3. Send `buy` with a higher gas price (or via a builder bundle) in the block before/just before the victim's transaction.
4. Let the victim trade at the worse price (they receive less, the pool is more skewed).
5. Send `sell` immediately after, realising the price impact. Net profit = victim's slippage − fees − gas. Repeat per victim, or bundle several victims if the block includes a batch.

## False positives

- `minOut` is enforced by an outer contract/keeper that computes it from an off-chain quote and the inner function is `internal`/`onlyRouter`.
- The swap is over a curve with a hard bound (e.g. `require(amountOut >= amountIn * (1 - maxSlippage))` inside the strategy).
- The protocol is the only liquidity and the "swap" is a 1:1 redemption (no price impact possible).
- `deadline` is validated by the relayer/sequencer (e.g. cross-chain message expiry in a Merkle proof with a timestamp).
- Sandwiches are economically impossible because the pool is deep relative to the maximum transaction size the protocol accepts.

## Confirmed examples

1. **SWC-114 – Transaction Order Dependence** (registry): formal description of front-running/sandwiching of a trade whose bound is missing. https://swcregistry.io/docs/SWC-114
2. **Uniswap V2 Router02 `swapExactTokensForTokens(amountIn, amountOutMin, path, to, deadline)`** — the interface itself documents `amountOutMin` and `deadline` as the protections; any wrapper that hard-codes `0` / `type(uint256).max` removes both. https://docs.uniswap.org/contracts/v2/reference/smart-contracts/router-02
3. **ERC-4626 `withdraw(assets, receiver, owner)` / `redeem(shares, …)`** — the spec requires `previewWithdraw`/`previewRedeem` to be used as the user's bound; a vault that redeems through a strategy swap without honouring the preview breaks the guarantee. https://eips.ethereum.org/EIPS/eip-4626

*Note: I did not identify a single well-documented mainnet incident whose published root cause is exclusively "missing slippage" (most such losses are attributed to MEV and are not itemised publicly). The three references above are verified specifications, not incidents.*
