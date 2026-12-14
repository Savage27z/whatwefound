# design.incentive-mismatch

**When to look for this:** the protocol's *intended* behaviour creates a profitable strategy that harms it — mint/redeem mechanics that reward exit at the expense of the peg, liquidations that reward the liquidator more than they restore solvency, reward emissions whose marginal dollar attracts more capital than it pays for, or an auction whose settlement price is always worse than simply waiting.

## Shape of the bug

No single line is wrong; the equilibrium is. Canonical shapes: (a) **reflexive collateral** — a stablecoin/derivative that is collateralised by its own governance token, so a fall in the token's price triggers liquidations that push the price further down (Iron Finance's TITAN); (b) **mint/redeem arbitrage against the peg** — the protocol lets anyone mint 1 unit for a fixed basket while the market price is below 1, so the profit-maximising move is to *exit* (the "bank run" asymmetry: redemption is instant while collateral is illiquid); (c) **liquidity mining that is cheaper to farm than to hold** — emissions paid to a pool whose depositors dump immediately, creating a death spiral of TVL and price; (d) **auction/liquidation mechanism with a reserve price below fair value** so bidders wait for the worst outcome, and solvency is never restored; (e) **!bribes/gauge vote-buying** where the reward for voting exceeds the value of the thing being voted on.

## Where it lives

- Algorithmic/partially-collateralised stablecoins (seigniorage, rebasing, LST-collateralised)
- Liquidations with a bonus larger than the bad debt they prevent
- Emission schedules (MasterChef forks, ve(3,3), "Olympus-style" bonds)
- Auctions (Dutch, batch, "reserve price" mechanisms) and stability pools
- Insurance/backstop mechanisms funded by the party they protect
- Any "deposit for a guaranteed APY" where the APY is paid by later depositors

## Smell list

1. The protocol's own token (or a token whose price is a function of the protocol's TVL) is accepted as collateral or as the denominator of the peg.
2. Redemption is instantaneous and uncapped while collateral is one-directional (no exit fee, no queue, no redemption cap).
3. Liquidation bonus + close factor chosen so the liquidator's profit exceeds the value of solvency restored (see `logic.liquidation-logic`).
4. Emission rate per block is set without reference to fee revenue, and the emitted token is the same token that is deposited.
5. An auction with `reservePrice` below oracle price and no time limit, so the rational bid is exactly the reserve.
6. A "guaranteed APY" whose source is printed tokens rather than revenue.
7. Any parameter set by governance with a short timelock where a single large voter is the main beneficiary.
8. No withdrawal queue/fee in a vault whose underlying is a long-unbonding asset (staking, LRT) — first-out gains at the expense of last-out.

## Grep / search strings

```bash
rg -n --glob '*.sol' 'emit\w*\(|rewardRate|emissionRate|mint\(.*reward' 
rg -n --glob '*.sol' 'reservePrice|startPrice|minPrice|auction'
rg -n --glob '*.sol' 'collateral.*(token|gov|protocol)|peg|seigniorage|redeem'
rg -n --glob '*.sol' 'withdrawalQueue|unstake|unbonding|cooldown|exitFee'
rg -n --glob '*.sol' 'apr|apy|yield'
```

## Invariants to break

1. `assert(pegHoldsUnderStress)` — simulate a 50% drop in the collateral token and assert the stable asset stays within its band and redemptions remain honoured.
2. `assert(protocolSolventAfterLiquidation)` — for the worst realistic price path, liquidations reduce bad debt (not just move collateral).
3. `assert(emissions <= feeRevenue * maxSubsidyRatio)` over a month — no perpetual subsidy.
4. `assert(firstMoverAdvantage <= fee)` — exiting early must not be strictly better than staying (test by comparing exit at t vs t+1 under stress).
5. `assert(collateralValue` is not correlated with `stableCoinPrice`)` — no reflexive loop in the risk model.

## Attack recipe

1. Identify the asymmetry: which direction of flow is cheaper for the holder than for the protocol (instant redeem, bonus > debt saved, emissions > fees)?
2. Take the "rational" side at scale: redeem/mint the full amount the protocol allows, or deposit-and-dump the emission token.
3. Force the reflexivity: if collateral is the protocol's own token, sell it to trigger liquidations that sell it further (a coordinated loop with borrowed capital).
4. Exit the stable asset through the deepest venue while the mechanism still honours 1:1; any remaining position is exited via the insurance/backstop.
5. Keep the profit in a different asset; the loss is borne by late depositors and the backstop.

## False positives

- Redemption is rate-limited/queued with a fee that exceeds the arbitrage, and the collateral is external and deep.
- Emissions are funded from realised revenue (fees) with a cap, and the emitted token is not the deposited asset.
- The collateral basket excludes the protocol's own token by construction (e.g. an allowlist of ETH/stETH/USDC).
- The liquidation bonus is below the bad-debt threshold and the auction has a time-bounded reserve above fair value.
- The mechanism is a *deliberate* subsidy with a documented budget and expiration (a grant, not a bug).

## Confirmed examples

1. **Iron Finance, 2021-06-16** (Polygon, TITAN collapsed to ~0). IRON was partially collateralised by TITAN, the protocol's own token: when large holders redeemed, the redemption sold TITAN, which lowered collateral value, which triggered more redemptions — a reflexive bank run that no single code line caused. https://rekt.news/iron-finance-rekt
2. **PancakeBunny, 2021-05-19** (BSC, $45M): the reward mechanism minted BUNNY based on an intra-block BNB/BUNNY price, so a rational actor's best move was to inflate the price, mint, and dump — the incentive structure itself created the exploit. https://rekt.news/pancakebunny-rekt
3. **Alchemix, 2021-06** (Ethereum). The `alETH`/`alUSD` design credited yield *ahead* of the underlying being earned; an accounting/design mismatch let a user borrow against future yield that the protocol had not yet realised, and the resulting shortfall had to be socialised. https://rekt.news/alchemix-rekt
