# logic.precision-rounding

**When to look for this:** any chain of `*` and `/` in share, fee, interest or price math — especially where the division happens before the multiplication, where two different scale factors (1e18, 1e6, 1e27, 1e8) are combined, or where a round trip `deposit → withdraw` is expected to return the input.

## Shape of the bug

Integer arithmetic loses value in a direction the attacker chooses. Concrete shapes: (a) `(a / b) * c` — the division truncates before the multiplication, so the result is 0 whenever `a < b`, and an attacker who can make `a` small or `b` large zeros out a fee, a share count or a liquidation threshold; (b) mixed decimals (`1e18` scaling applied to a 1e6-decimals token) inflates or deflates by 1e12 — amplified into free money when the ratio feeds a borrow limit; (c) a per-iteration truncation inside a loop (1000 iterations × 1 wei of dust = 1000 wei extracted per transaction, repeated with a flash loan); (d) rounding that favours the user on *both* legs of a conversion (`deposit` rounds shares up, `withdraw` rounds assets up), so a deposit→withdraw round trip returns more than was put in; (e) `uint256` division producing 0 inside a `require(x > 0)` that was never written, letting a zero-value operation still move state.

## Where it lives

- Vaults and lending markets: `convertToShares`/`convertToAssets`, `rayMul`/`rayDiv`, `wadMul`, `liquidityIndex`
- Interest accrual: `borrowRate * timeDelta / SECONDS_PER_YEAR / RAY`
- Fees: `amount * feeBps / 10_000` where `amount` can be dust
- Oracles: normalization between feed decimals (8) and protocol decimals (18)
- AMM math: `getAmountOut`, concentrated-liquidity `sqrtPriceX96` conversions
- Reward accounting: `rewardPerToken` and `userAccrued`

## Smell list

1. Division before multiplication in the same expression: `(x / y) * z`, or `x * (y / 1e18)`.
2. Hard-coded scale literals `1e18`/`1e27`/`1e8` applied to a value whose decimals come from `token.decimals()` at runtime.
3. `unchecked { }` block wrapping a subtraction in a share/asset conversion.
4. A conversion used in both directions where at least one direction is not rounded toward the protocol (`mulDiv` with `Math.Rounding.Up` on the withdraw leg, `Down` on the deposit leg is correct; both-down or both-up is a leak).
5. `require(shares > 0)` / `require(assets > 0)` missing after a division, so a zero-quantity operation is accepted.
6. Loops that accumulate truncated per-item values (`for (…) total += amt * share / supply;`) where the truncation dust can be captured.
7. `int256`/`uint256` conversions around `1e27` RAY math that can overflow when multiplied by a timestamp delta.
8. Liquidation threshold or health factor computed as an integer percentage that exactly equals the position value at the boundary (`>=` vs `>`), allowing a self-liquidation for profit.

## Grep / search strings

```bash
rg -n --glob '*.sol' '\)\s*/\s*[A-Za-z0-9_]+\s*\)\s*\*|/\s*1e\d+\s*\*'
rg -n --glob '*.sol' '1e18|1e27|1e8|1e6|RAY|WAD'
rg -n --glob '*.sol' 'unchecked\s*\{'
rg -n --glob '*.sol' 'mulDiv|Rounding\.(Up|Down)'
rg -n --glob '*.sol' 'decimals\(\)' | rg -v 'normalize|scale|1e'
rg -n --glob '*.sol' 'convertTo(Shares|Assets)|preview(Deposit|Redeem|Withdraw)'
```

## Invariants to break

1. `assert(withdraw(deposit(x)) <= x)` for all `x` — a round trip must never return more than it took (run it as a fuzz/invariant over 1 wei … 1e24).
2. `assert(x <= convertToAssets(convertToShares(x)) + 1)` and `assert(convertToShares(convertToAssets(s)) <= s)` — the two conversions must round in the protocol's favour on each leg.
3. `assert(sum(userShares) == totalSupply)` and `assert(totalAssets * 1e18 >= sumOfUserAssets * 1e18)` after every entrypoint.
4. `assert(healthFactor(account) >= 1e18 || !canBorrow(account))` — the boundary check must not be satisfiable by a 1-wei position.

## Attack recipe

1. Locate the conversion used by a value-moving path (borrow limit, share price, fee). Compute the truncation error symbolically: `err = (num mod den) / den`.
2. Find the direction: can you make `num < den` (result 0) or `num` just below a multiple of `den` (result 1 wei low) while the reciprocal leg rounds up?
3. Build a loop: each iteration performs the asymmetric conversion once. With a flash loan of size S, each iteration extracts `err(S)`; run 100-10 000 iterations in one transaction while gas allows.
4. For share/asset asymmetry: `deposit(x)` → `withdraw(all)` → repeat; for fee math: split a large transfer into `n` dust transfers so each fee rounds to 0.
5. Repay the flash loan and keep the accumulated dust; scale up by increasing S rather than iteration count when the error is proportional.

## False positives

- `mulDiv` from Solady/PRBMath with explicit rounding direction, and both legs rounding toward the protocol.
- The truncation is bounded by 1 wei per call and the protocol charges a fee larger than that per call (extraction is negative).
- Decimals are normalized at the boundary (`_normalize(price, feedDecimals, 18)`) and the literal only appears in the normalizer.
- `unchecked` block on values that cannot underflow by construction (e.g. `a - b` guarded by `if (a > b)`).
- Zero-amount operations revert in a modifier (`nonZero`).

## Confirmed examples

1. **Indexed Finance, 2021-10-14** (Ethereum, ~$16M). The attacker exploited a rounding/price-calculation flaw in the Index pool's rebalancing logic: by pushing a pool into a state where a tiny input produced a disproportionate share of the pool, they drained the INDEX and DEFI5 pools and exited via Tornado Cash. The public post-mortems describe the primary cause as an arithmetic/rounding error in the pool's accounting rather than a compromise. https://rekt.news/indexed-finance-rekt
2. **Radiant Capital, 2024-01-02** (Arbitrum, $4.5M). A newly activated Compound-style market with zero supply let the attacker exploit the rounding of `totalSupply`/`liquidityIndex` in the first mint, obtaining shares far in excess of the assets deposited and borrowing against them. https://rekt.news/radiant-capital-rekt
3. **ERC-4626 specification** (rounding rules): `convertToShares` must round down, `convertToAssets` must round up, `previewDeposit` down, `previewRedeem` down, `previewMint` up, `previewWithdraw` up — the spec exists because rounding in the wrong direction leaks value. https://eips.ethereum.org/EIPS/eip-4626
