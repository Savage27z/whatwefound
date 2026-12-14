# Per-protocol precedent: bug classes that have actually bitten each codebase

84 records, each tagged with its protocol. `records.jsonl` is the machine-readable corpus; this file is the
reading order. For each protocol the shapes are ranked by how load-bearing they are when you audit a fork:
recurrence across the protocol's own history first, then blast radius.

Method and honesty notes:

- `incident` records are drawn from public post-mortems, governance posts and on-chain analysis; `finding`
  records are audit-contest or review findings, or code-level properties of the protocol's own architecture.
- Every `root_cause` describes the protocol's own mechanism (debt shares, indices, tick crossing, auction
  mechanics) rather than a generic class name, because that is what transfers to a fork.
- Loss figures appear only where a public source states them; otherwise `loss_usd` is null and the note says
  why. Replay blocks are null everywhere: none of these were reproduced on a fork, so every record is
  `verified: not-applicable` or `unverified` rather than claiming a run.
- Confidence is `medium` for most design-level findings and `high` where a post-mortem or audit report is
  cited directly. Nothing here is asserted at `high` without a reference that says the same thing.

---

## Aave (v2 / v3 / GHO) — 6 records

1. **Collateral that cannot be liquidated at the oracle price becomes bad debt.** Health factor is
   oracle-weighted collateral over debt, and the liquidation bonus is a constant, so nothing pins a position's
   size to the collateral's executable depth. `aave-2022-11-crv-short-bad-debt`
2. **GHO's discount mechanism is a reward accumulator wired into a token transfer hook.** Three separate
   defects came out of that seam: self-transfers double-counting the discount token
   (`aave-2023-11-gho-discount-self-transfer`), the discount lock being reachable through the hook
   (`aave-2022-11-gho-discount-lock-bypass`), and the discount being applied to accrued interest instead of
   the rate (`aave-2022-11-gho-discount-on-interest`).
3. **Rate changes on non-virtual-accounted reserves are instantaneous, so the utilisation delta is sandwichable.**
   `aave-2025-01-eliminate-deficit-sandwich`
4. **Cross-chain mint authority (Portal) credits an interest-bearing scaled balance before the backing arrives.**
   `aave-2023-05-portal-unbacked-mint`

Fork inheritance: the aToken scaled-balance model means any "shares" arithmetic bug shows up as a
first-depositor or dust problem; eMode and isolation mode are the only structural caps, so a fork that adds
collateral assets without caps inherits shape 1 by default.

## Compound and its forks — 8 records

1. **`exchangeRate` is derived from the market contract's own token balance, so a donation inflates collateral.**
   The fork family has paid for this repeatedly: Gnosis 2022 (`compound-2022-03-agave-empty-market-flashloan`),
   Optimism 2023 (`compound-2023-04-hundred-redeem-rounding`), Optimism 2024
   (`compound-2024-05-sonne-donation-exchange-rate`) and again on a different chain in 2024
   (`compound-2024-02-starlay-share-rounding`). The variants differ only in how the market is pushed to a
   near-zero supply and whether `redeemUnderlying` truncation or borrowing is the payout leg.
2. **Emission indices are lazily accrued, so a speed change applied before accrual pays retroactively.**
   `compound-2021-09-comp-speed-retroactive`
3. **Collateral priced through a manipulable vault share price, reached via a token callback.**
   `compound-2021-10-cream-yusd-vault-oracle`
4. **Native governance token as uncapped collateral plus a constant liquidation incentive.**
   `compound-2021-05-venus-xvs-liquidation-cascade`
5. **Per-user accounting credited with the nominal amount rather than the measured balance delta.**
   `compound-2022-08-comet-fee-on-transfer-credit`

Fork inheritance: shapes 1 and 2 are the two invariants to test first — `totalSupply` has a floor whenever
`collateralFactor > 0`, and every accumulator is accrued in the same call that changes its rate.

## Uniswap (v2 / v3 / v4 / hooks) — 8 records

1. **The pool's live state used as a price.** v2 reserves (`uniswap-2022-04-inverse-inv-spot-oracle`,
   `uniswap-2022-05-v2-skim-reserve-divergence`) and v3 position value (`uniswap-2024-01-gamma-hypervisor-share-price`).
2. **A TWAP whose window is shorter than the attacker's holding period is just a spot price with extra steps.**
   `uniswap-2023-06-v3-twap-window-finding`
3. **Concentrated-liquidity arithmetic: tick crossings and delta-vs-recompute.** KyberSwap's phantom liquidity
   (`uniswap-2023-11-kyberswap-tick-precision`) and Bunni's asymmetric hook rounding
   (`uniswap-2025-09-bunni-hook-rounding`) are the same failure: an incremental ledger that no longer equals the
   sum of positions.
4. **The hook is the trust boundary in v4.** Cork's unauthenticated `beforeSwap`
   (`uniswap-2025-05-cork-hook-access`) and the `BeforeSwapDelta` settlement obligation
   (`uniswap-2024-05-v4-before-swap-delta`).

Fork inheritance: v2 forks live or die on `getReserves` versus `balanceOf`; v3 forks on whether liquidity is
re-derived per crossing; v4 forks on whether every hook entry point checks `msg.sender == poolManager` and
settles its own delta.

## Curve (Vyper pools, crvUSD, stableswap-ng) — 7 records

1. **`get_virtual_price` is invariant over supply, so it moves with a single imbalanced trade or removal.**
   `curve-2021-10-virtual-price-manipulation`, and the vault-side instance `curve-2023-07-conic-omnipool`.
2. **Reentrancy reintroduced by the compiler.** The `@nonreentrant` decorator did not emit a working guard in
   Vyper 0.2.15/0.2.16/0.3.0, so pools transferred ETH before finalising state. `curve-2023-07-vyper-nonreentrant`
3. **Views that are inconsistent mid-update.** `tweak_price` after the transfer in tricrypto-ng
   (`curve-2022-12-tricrypto-ng-readonly`).
4. **Oracle windows and staleness in the crvUSD/stableswap-ng stack:** a short `ma_exp_time`
   (`curve-2024-09-stableswap-ng-ma-window`) and a silent last-price fallback
   (`curve-2023-05-crvusd-price-aggregator-stale`).
5. **Soft liquidation realises collateral through the protocol's own AMM bands.** `curve-2024-06-crvusd-llamma-liquidation`

Fork inheritance: never price Curve LP from one block's state; check the compiled Vyper version against the
reentrancy advisory; and treat any pool view called inside a callback as untrusted.

## Balancer — 5 records

1. **Rounding direction inside invariant math.** The 2025 ComposableStable loss came from `_upscale` rounding
   down on the exact-out leg, magnified by rate providers, low liquidity and a `batchSwap` that could flash-swap
   the pool's own BPT. `balancer-2025-11-composable-stable-rounding`
2. **Read-only reentrancy through the BPT rate.** `balancer-2023-04-sentiment-readonly`
3. **Accounting by requested amount instead of balance delta.** `balancer-2020-06-sta-fee-on-transfer`
4. **Linear pools importing a manipulable wrapper rate**, and the admin path that moves the target range in one
   call: `balancer-2023-08-linear-pool-wrapped-rate`, `balancer-2022-06-linear-pool-settargets`

Fork inheritance: the Vault being non-reentrant does not protect integrators; the pool's view functions are the
attack surface. Round up on the input leg and down on the output leg, always.

## MakerDAO / Sky — 6 records

1. **Auction mechanism failure under correlated stress.** Zero-bid auctions in March 2020 because bidders needed
   pre-funded DAI. `maker-2020-03-black-thursday-auction-failure`
2. **Dust floors that strand debt.** `Cat.bite`'s remainder check (`maker-2021-05-cat-dust-remainder`),
   `Clipper`'s sub-dust tab (`maker-2022-03-clipper-tab-dust-yank`), and `vat` art/tab rounding
   (`maker-2023-02-vat-frob-rounding-dust`) are three views of one invariant: no position may be left
   liquidatable but uncloseable.
3. **Governance weight from a transferable, borrowable balance.** `maker-2020-10-mkr-flash-loan-governance`
4. **Keeper actions that move a rate in one call.** `maker-2023-09-d3m-exec-sandwich`

Fork inheritance: the liquidation module is the protocol. If a fork changes the auction format without changing
who can bid and with what capital, shape 1 comes back on the next gap.

## Lido — 5 records

1. **Withdrawal-queue claim accounting.** A hint used as a lookup key let a claimer select an undiscounted
   checkpoint. `lido-2023-02-withdrawal-discount-bypass`
2. **Discrete rebase reports are sandwichable.** `lido-2021-11-rebase-snipe`
3. **ETH-send ordering in the claim path.** `lido-2022-08-claim-withdrawal-reentrancy`
4. **Share/balance conversion edge cases** (zero `totalShares`). `lido-2021-06-zero-total-shares-transfer`
5. **Deposit front-running by the party that holds the validator key.** `lido-2022-05-deposit-frontrun-validator`

Fork inheritance: any rebasing-share token must be priced and settled from one snapshot, and every queue index
must be validated rather than trusted as a hint.

## EigenLayer — 5 records

1. **Share minting against `balanceOf`.** `StrategyBase`'s inflation surface and its 1e9 floor.
   `eigenlayer-2023-04-strategybase-inflation`
2. **Replay across contexts.** Beacon proofs not bound to the pod (`eigenlayer-2024-06-eigenpod-proof-replay`) and
   registration digests whose salt is chosen by the counterparty
   (`eigenlayer-2024-11-avs-registration-sig-replay`).
3. **Merkle claims whose payout address is outside the committed leaf.** `eigenlayer-2024-10-rewards-claim-recipient`
4. **Queued-withdrawal shares that are no longer slashable.** `eigenlayer-2024-04-queued-withdrawal-slashing-gap`

Fork inheritance: restaking protocols are proof systems first. Every proof needs (subject, context, nonce)
binding, and every share ledger needs a virtual offset.

## Pendle — 4 records

1. **Integrators trusting permissionless market registration.** Penpie's harvest reentrancy through a fake market
   (`pendle-2024-09-penpie-fake-market-reentrancy`) is the incident; the general failure is treating a factory
   event as a trust signal (`pendle-2024-02-permissionless-market-trust`).
2. **SY exchange rate as the yield index.** A donation to the wrapper lifts the index YT interest is measured
   against. `pendle-2024-03-sy-exchange-rate-inflation`
3. **Asymmetric index updates on negative yield.** `pendle-2024-01-negative-rebase-interest-loss`

Fork inheritance: the PT/YT split makes the SY rate the single most important number in the system; it must be
donation-proof and symmetric in both directions.

## Morpho — 5 records

1. **Oracle-agnostic markets make market creation the risk.** The PAXG market's mis-scaled feed borrowed ~$230K
   against ~$350 of collateral. `morpho-2024-10-paxg-oracle-scale`
2. **Bad debt must be a first-class accumulator.** Without it a loss-making liquidation makes
   `totalBorrowAssets` inconsistent and bricks withdrawals (`morpho-2024-05-bad-debt-underflow`); with no
   incentive to clear collateral-free debt, the position just accrues forever
   (`morpho-2023-12-liquidate-zero-collateral-loop`).
3. **Virtual shares prevent inflation but create dust that cannot be closed.** `morpho-2023-11-virtual-share-dust`
4. **Vault-level liquidity ordering is curator-controlled.** `morpho-2024-06-metamorpho-withdraw-queue`

Fork inheritance: Morpho's core is deliberately minimal, so nearly every real bug in a fork will be in the
oracle, the LLTV/scale configuration, or the vault layer built on top.

## GMX (v1 and v2) — 5 records

1. **Oracle-priced execution without size-dependent impact.** Zero-slippage AVAX positions against GLP
   (`gmx-2022-09-avax-zero-slippage`) and the path-dependent price-impact rebate that replaced it
   (`gmx-2024-08-v2-price-impact-sandwich`).
2. **The pool is the counterparty, so shortfalls are bad debt.** `gmx-2023-04-v1-liquidation-bad-debt`
3. **A shared router holding transient user balances.** `gmx-2024-06-v2-exchange-router-stranded-funds`
4. **Market-token shares priced from pool value.** `gmx-2024-02-v2-market-token-inflation`

Fork inheritance: GMX is a counterparty-risk system, not an order book. Every parameter that makes trading cheap
(depth, oracle, fees) is paid for by LPs, and shape 1 is what that trade-off costs.

## Synthetix — 4 records

1. **Prices that update in discrete, public transactions.** The sETH front-run that produced fee reclamation
   (`synthetix-2020-06-seth-oracle-frontrun`) and the settle-time parameter read that broke its accounting
   (`synthetix-2020-11-fee-reclamation-settle`).
2. **Lazily accrued funding inside the liquidation trigger.** `synthetix-2022-07-perps-funding-liquidation`
3. **Reward-rate setters that do not accrue first.** The pattern every Synthetix-derived farm copies.
   `synthetix-2021-08-stakingrewards-notify-order`

Fork inheritance: if a fork copies `StakingRewards` without the `updateReward` modifier on every mutating path, it
has shape 3 whether or not it knows it.

## Liquity — 4 records

1. **Coupled accumulators with separately snapshotted users.** `liquity-2021-04-stability-pool-scale-loss`
2. **Bounded loops that let the caller choose what they skip.** `liquity-2021-05-redemption-iteration-cap`
3. **Chainlink answers consumed without round completeness or age.** `liquity-2021-06-chainlink-round-completeness`
4. **Per-recipient truncation in redistribution.** `liquity-2022-02-redistribution-dust`

Fork inheritance: Liquity's design is unusually clean, so its bugs are all in the seams — accumulator ordering,
loop bounds, oracle validation, and integer division across many recipients.

## Convex — 4 records

1. **Reward accounting is the whole protocol, and it is fragile in four distinct ways:** a withdraw path that
   checkpoints without paying (`convex-2021-06-base-reward-pool-claim-flag`), rewards funded while
   `totalSupply == 0` (`convex-2022-03-empty-period-reward-loss`), a virtual balance borrowed from another
   contract's live balance (`convex-2023-01-virtual-balance-claim`), and an unbounded `extraRewards` loop that
   can block every exit (`convex-2022-06-extra-rewards-loop`).

## Yearn — 4 records

1. **The strategy is the trust boundary.** A mis-pointed legacy strategy made `pricePerShare` meaningless
   (`yearn-2023-02-yusdt-misconfiguration`); a strategy that values and exits through the same manipulable pool
   made the vault's reported assets attacker-controlled (`yearn-2021-02-v1-dai-curve-strategy`).
2. **Loss tolerance delegated to code the vault cannot verify.** `yearn-2022-09-maxloss-delegation`
3. **Trusted loss reports applied to vault-wide debt.** `yearn-2021-12-vaultv2-report-loss-underflow`

## Silo — 4 records

1. **Per-silo solvency in a two-asset pair.** Each silo sees only its own debt and the paired collateral, so a
   mutual pair can be insolvent in aggregate while both checks pass (`silo-2024-09-mutual-ltv-pair`), and
   unaccrued interest is invisible to the check (`silo-2024-03-solvency-stale-accrual`).
2. **Config authority outliving the deposit.** `silo-2023-05-factory-config-owner`
3. **Chained rounding in liquidation conversion.** `silo-2025-06-liquidation-share-rounding`

---

## Cross-protocol shapes (the ones that recur far beyond one codebase)

| Shape | Where it appears |
|---|---|
| Donation / `balanceOf`-derived share price | Compound forks (4 records), EigenLayer, GMX v2, Pendle SY, Yearn v1, Balancer, Morpho-adjacent vaults |
| Accumulator checkpointed after the rate or event changes | Compound COMP speeds, Synthetix `StakingRewards`, Convex, Liquity SP, Yearn report |
| Rounding direction chosen without reference to who benefits | Curve virtual price, Balancer `_upscale`, Compound `redeemUnderlying`, Silo liquidation, Morpho virtual shares, Liquity redistribution |
| Oracle window shorter than the manipulation cost | Uniswap v3 TWAP, Curve `ma_exp_time`, GMX dual feed, Morpho LP oracle, Aave liquidation bonus |
| Callback / hook with no caller authentication | Cork, Penpie's fake market (Pendle), EigenLayer proofs, Lido claim, CREAM's ERC777 |
| Dust floor that leaves a position uncloseable | Maker (`bite`, `Clipper`), Morpho (zero collateral, virtual shares), Liquity redistribution, GMX liquidation fee |
| Privileged parameter change applied to existing positions | Silo config owner, Aave Portal adapter, Balancer `setTargets`, Maker D3M exec |

## Coverage and gaps

Counts: 84 records, 27 incidents and 57 findings; 16 protocols; 17 records carry a published loss figure
(~$417M cited in total, dominated by the Balancer 2025 and CREAM 2021 events). Confidence: 28 high, 55 medium,
1 low. Chains: Ethereum 73, Arbitrum 21, Optimism 9, Base 7, Avalanche 6, Polygon 5, BSC 2, Gnosis 2,
Fantom 1, other 1.

Known gaps and thin spots:

- **No Solana / Move / Cosmos records.** The brief stayed inside these EVM codebases; the taxonomy ids for those
  runtimes (`solana.*`, `move.*`, `cosmos.ibc-replay`) are unused, so a fork audit targeting them gets no
  precedent here.
- **Euler, Aave's V2 stable-rate debt, and the L2 sequencer-downtime class are not covered.** Euler's March 2023
  self-liquidation via an unchecked donation would be the canonical `logic.self-reference` record; it is out of
  the listed scope and is not included rather than being folded under a protocol it does not belong to.
- **crvUSD and Pendle have no confirmed public loss events** in this corpus; their records are design-level
  findings and are marked `medium`. If a fork is being audited for those, treat them as hypotheses to test, not
  as history.
- **Recurrence counts understate severity for forks.** The four Compound-fork donation records are one shape;
  they are separate records because they sit on different chains with different enablers (flash loan, timelock,
  truncation), and those enablers are what a fork audit actually needs.
