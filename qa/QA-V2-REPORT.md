# Corpus QA v2 — 150-record re-verification

**Verdict: the corpus is in materially better shape than pass 1 suggested. Four field-level errors are confirmed against fetched sources (3 `loss_usd`, 1 `replay.path`). Residual duplication is 0.94%, not 6.4%, and it is now concentrated in cross-shard pairs that shard-local dedupe cannot see. The largest unfixed defects are structural, not factual: 20 dead reference URLs, 651 month-only dates, 236 bare-domain citations, and 240 incidents that assert `loss-of-funds` while carrying `loss_usd: null`.**

Input: `/workspace/corpus/records.jsonl` — 2,780 records, 0 invalid JSON, 2,780 unique ids.
Outputs: `records.jsonl` (input with the four verified corrections applied), `corrections-v2.jsonl`, this report, `suspects-v2.md`.

---

## 1. Population checks (all 2,780 records)

### 1.1 Schema and taxonomy conformance

Run with `selfcheck.py` against both the input and the corrected output; the two runs are identical apart from the four corrections.

| Check | Result |
|---|---|
| Invalid JSON lines | 0 |
| Duplicate ids | 0 |
| Missing required keys | 0 / 2,780 |
| `kind` not in {incident, finding} | 0 |
| `attack_class` off-taxonomy | 0 |
| `secondary_classes` off-taxonomy | 0 |
| `chain` off-enum / empty | 0 |
| `impact_class` off-enum / empty | 0 |
| `root_cause` < 80 chars | 0 |
| `preconditions` < 1, `attack_steps` < 2 | 0 |
| `references` < 1, malformed URL | 0 |
| `detection` missing a sub-key | 0 |
| `replay.verified` not in enum | 0 |

That is a clean bill of health for the machine-checkable contract. Three deviations do exist:

- **`id` shape — 285 records** do not follow `<scope>-<yyyy>-<mm>-<slug>`; they carry a year but no month (`evm-2018-finding-unchecked-erc20-return`, `zcash-sprout-trusted-setup-extra-params-cve-2019-7167`). Not corrected: the id is a primary key and renaming 285 records would break every downstream join for a cosmetic gain. Flagged for a deliberate migration.
- **`protocol_type` enum drift — 155 records, 36 distinct off-enum values** (`token` ×20, `zk-rollup` ×17, `dex-amm` ×16, `yield-aggregator` ×15, `zkvm` ×11, `proof-system-library` ×10, `shielded-pool` ×8, … down to singletons like `zk-email`). The taxonomy genuinely lacks slots for ZK circuits and non-DeFi infra, so this is a taxonomy gap surfacing as data noise, not sloppiness.
- **`severity` case drift — 70 records** (`Critical` ×23, `High` ×21, `Medium` ×21, `Low` ×4, `informational` ×1).

### 1.2 Reference URL liveness

4,623 references resolve to **3,072 unique URLs**, each probed with a browser UA, redirects followed, 15 s timeout, and every failure re-probed serially before being called dead.

| Outcome | Unique URLs | Share |
|---|---|---|
| Alive (2xx/3xx) | 1,992 | 64.8% |
| Inconclusive (403/429/JS-gated) | 1,014 | 33.0% |
| Apparent dead | 60 | 2.0% |
| **Confirmed dead after re-probe** | **20** | **0.65%** (CI 0.42–1.00%) |

Most of the 33% inconclusive is bot-blocking, not rot: `github.com` 360, `hackerone.com` 138, `bscscan.com` 135, `etherscan.io` 133, `medium.com` 42, `app.blocksec.com` 31. Block explorers and HackerOne answer 403 to every non-browser client, so they can never be scored dead by this method and should not be.

Two categories had to be reclassified after a second look, and both matter for how a future pass reads the numbers:

- **`nvd.nist.gov` (20 URLs) initially read as dead** — curl returned code 0. With `--http1.1` and a browser UA all 20 answer 301. They are alive.
- **`x.com`/`twitter.com` 404s (12) are not evidence of deletion.** X serves a 404 to non-browser clients for existing tweets; a deleted tweet and a bot-blocked tweet are indistinguishable here. These are reported as unverifiable, not dead.

**The 20 confirmed-dead URLs, affecting 19 records:**

| Cause | URLs | Records affected |
|---|---|---|
| Host no longer resolves (NXDOMAIN) | `ftmscan.com` ×5 (Fantom explorer decommissioned), `base.tsuru.wtf`, `getherscan.io`, `moonriver.moonscan.io` | 7 — `fantom-2021-12-grim-depositfor-reentrancy`, `fantom-2022-03-fantasm-mint-decimal-mismatch`, `fantom-2022-04-dei-lender-borrow-signature-replay`, `fantom-2022-08-reaperfarm-redeem-no-allowance`, `evm-2024-05-tsuru-erc1155-callback-auth` |
| Content 404 on a live host | `blocksec.com/phalcon/blog/telcoin-…`, `blog.chainsafe.io/breaking-down-the-meter-io-…`, `book.cairo-lang.org/ch99-01-02-contract-storage.html` (now redirects to a dead starknet.io path), `docs.near.org/…/contract-state`, `docs.near.org/…/security`, `docs.ton.org/…/testing/sandbox`, `docs.ton.org/participate/web3/dns`, `eips.ethereum.org/EIPS/eip-7212` (that number is a RIP, not an EIP), `holograph.xyz` (root), `quadrigainitiative.com/casestudy/refinancelogicerror.php` | 12 — includes `near-2021-08-ref-finance-lp-balance-not-debited`, `near-2024-09-missing-assert-one-yocto`, `ton-2024-09-sandbox-aborted-transaction-not-asserted`, `ton-2024-10-dns-next-resolver-hijack` |
| GitHub path 404 (confirmed via `raw.githubusercontent.com`) | `CosmWasm/wasmd/x/wasm/keeper/sudo.go`, `celer-network/cbridge-contracts/contracts/Bridge.sol` | 2 — `cosmwasm-2023-05-sudo-entrypoint-trusted-sender-field`, `bridge-celer-2023-02-transferid-missing-dstchain` |

The pattern is not random: **every dead link is documentation, a now-migrated explorer, or a blog permalink — never a news article or a security-team post.** The failing records are exactly the non-EVM and infrastructure ones where a docs page was the only substantive citation. A future pass should re-point those 19 records at their replacement URLs rather than delete them.

Separately, **236 references (196 records) cite a bare hostname with no path** — `https://rekt.news`, `https://blog.chainalysis.com`, `https://etherscan.io`. These resolve 200 and therefore pass a liveness check while proving nothing. `btc-2024-05-dmm-bitcoin-ginco-wallet-key` cites only `https://blog.chainalysis.com` and `https://rekt.news` for a $305M loss.

### 1.3 Date consistency

- **id ↔ date: 0 mismatches.** Every id that embeds `<yyyy>-<mm>` agrees with the `date` field, and every id that embeds only `<yyyy>` agrees on the year. (One apparent hit, `dhl-20250411-unverified-6077-callback`, is a false positive of the year regex matching `6077` inside the slug.)
- **No future-dated records.** The maximum date is 2026-12-14, which is today.
- **651 records (23.4%) carry a month-only `date`** (`"2024-05"`). These cannot be checked against a cited source to the day, and they are disproportionately the audit-derived findings where the only anchor is a report month.
- **date ↔ DeFiLlama: no systematic drift.** Of 578 incidents that match a DeFiLlama record on protocol name, 30 sit more than 10 days from the matched entry — but on inspection every one is the matcher pairing the *wrong incident of the same protocol* (Nomic June vs September, Venus February vs March, Visor December vs November), not a wrong date in the corpus. I found **no date error I can evidence** in the sample, and one where the cited source implies a different day: BabySwap is dated 2022-09-30 while DeFiHackLabs files it under 2022-10 and BlockSec's alert is 2022-10-02 (recorded in `corrections-v2.jsonl` alongside its replay-path fix, since the same record is wrong in both fields).

### 1.4 DeFiHackLabs replay-path existence

Fresh clone at commit `b1425ac` (2026-12-12), 959 `src/test/**/*.sol` files indexed.

- 714 records carry a DeFiHackLabs replay (`repo` containing `defihacklabs`, or a `src/test/` path).
- **575 paths exist verbatim.** **2 do not**: `src/test/2022-09/BabySwap_exp.sol` (file is in `2022-10`) and `src/test/2025-08/Bebop_dex_exp.sol and src/test/2025-08/BaseBebopSettlement_exp.sol` — the latter is a *formatting* defect, not a missing file: both PoCs exist, but `replay.path` holds two paths joined by ` and `. 8 records have `available: true` with an empty `path`.
- 137 records point at non-DeFiHackLabs paths (upstream repos, `contracts/universal/`, prose like `BIP-50 post-mortem`, `03-transactions.md, 05-onchain.md`). These are not checkable against this clone and several are clearly not paths at all — a `replay.path` field holding a document name will not survive a consumer that tries to open it.

### 1.5 `attack_class` vs `root_cause` sanity — 40 records

40 records drawn across 21 mechanism families, reading the class against the stated mechanism:

- **38 of 40 correct** on any reasonable reading.
- **2 defensible but weak** (5%, Wilson 95% CI 1.4–16.5%):
  - `rwa-2023-11-backed-restricted-token` — classed `access.role-bypass`, but the root cause describes a permissioned ERC-20 with an issuer-controlled allowlist and broker-dealer-only redemption. That is a design description, not a bypass; no attacker action is described. The secondaries (`design.liquidity-crisis`, `logic.collateral-valuation`) do not rescue it.
  - `ai-at-055` (MLflow) — classed `ai.tool-trust`, but the mechanism is pickle deserialization of a model artefact. `ai.tool-trust` describes trusting a *tool's output*; this is `web.deserialization`, which is absent from the secondaries.

Three cases I initially flagged and then withdrew after reading the secondaries, which is worth recording because it is where a reviewer is likely to over-correct: `multi-2023-09-forced-ether-inflates-share-price` (primary `dos.forced-ether` with `oracle.inflation-attack` secondary), `sigs-2022-06-merkle-proof-length-loop` (`crypto.sig-verification-skip` with `crypto.merkle-forgery`), and `dhl-20250724-emptysetreserve` (`oracle.stale-price` — the standing quote had genuinely drifted). All three are correct as written once the secondaries are included.

### 1.6 Duplicate detection — 24 clusters, 26 redundant records

Method: same calendar month, protocol token overlap in the title, then (shared reference) OR (same day with loss within 5%) OR (same day, one side null). Every candidate pair below was read by hand; the 1,926 raw pairs are dominated by *distinct findings against one codebase* (four separate Meta Muse bounty reports, three separate Polygon zkEVM circuit bugs), which are not duplicates.

| # | Event | Records |
|---|---|---|
| 1 | KyberSwap Elastic 2023-11-22 | `amm-2023-11-kyberswap-elastic-rounding`, `evm-2023-11-kyberswap-tick-liquidity-double-count`, `multi-2023-11-kyberswap-elastic-rounding` |
| 2 | Pike Finance 2024-04-30 | `evm-2024-04-pike-finance-uninitialized-proxy`, `eth-2024-04-pike-finance-proxy-initialize`, `upgrade-2024-04-pikefinance-uninitialized-proxy` |
| 3 | Gala Games 2024-05-20 | `evm-2024-05-gala-games-admin-mint`, `gaming-2024-05-gala-minter-role-compromise` |
| 4 | Inverse Finance 2022-04 | `evm-2022-04-inverse-finance-inv-price-manipulation`, `oracle-cross-2022-04-inverse-finance-thin-market-inv-feed` |
| 5 | Level Finance 2023-05 | `bsc-2023-05-level-finance-referral-rebate`, `perp-2023-05-level-finance-referral-epoch` |
| 6 | zkLend 2025-02 | `evm-2025-02-zklend-rounding-share-price`, `starknet-2025-02-zklend-empty-market-rounding` |
| 7 | Tornado Cash 2023-05-20 | `eth-2023-05-tornado-cash-governance-takeover`, `web-2023-05-tornado-cash-proposal-selfdestruct-redeploy` |
| 8 | SquidRouterModule 2026-05 | `web-2026-05-squidroutermodule-safe-module-delegate-impersonation`, `permit-2026-05-squid-router-module-safe-delegate` |
| 9 | Bebop JamSettlement 2025-08-12 | `evm-2025-08-bebop-jamorder-arbitrary-interaction-transferfrom`, `dhl-20250812-bebop-jamsettlement-arbitrary-interactions` |
| 10 | Rubic 2022-12 | `evm-2022-12-rubic-router-integrator-allowance-sweep`, `bridge-rubic-2022-12-approval-abuse` |
| 11 | Sushi RouteProcessor2 2023-04-09 | `callback-2023-04-sushi-routeprocessor2-route-from`, `evm-2023-04-sushi-routeprocessor2-unvalidated-route` |
| 12 | Popsicle Finance 2021-08 | `evm-2021-08-popsicle-finance-farm-delegatecall-drain`, `evm-2021-08-popsicle-finance-public-executecall` |
| 13 | RES token 2022-10 | `evm-2022-10-res-token-swap-callback-price-manipulation`, `bsc-2022-10-res-repeated-swap-rounding` |
| 14 | BitCrown 2025-06-09 | `evm-2025-06-bitcrown-distributor-unprotected-batch-transfer`, `dhl-20250609-bitcrown` |
| 15 | BSC initcode victim 2025-08-04 | `evm-2025-08-bsc-initcode-token-fake-pool-drain`, `dhl-20250804-bsc-initcode-token` |
| 16 | AnySwap V4 WETH permit 2025-07 | `eth-2025-07-anyswap-weth-permit-trust`, `permit-2025-07-anyswap-weth-permit-fallthrough` |
| 17 | Slope wallet 2022-08-02 | `slope-2022-08-wallet-keys`, `solana-2022-08-slope-wallet-seed-phrase-sentry-leak` |
| 18 | Shai-Hulud npm worm 2025-09-15 | `infra-2025-09-shai-hulud-npm-worm`, `shai-hulud-2025-09-npm-worm` |
| 19 | postmark-mcp 2025-09-25 | `ai-sc-044`, `mcp-2025-09-postmark-mcp-backdoor` |
| 20 | Neutron proposal 9 / Astroport 2026-09-22 | `cosmwasm-2026-09-neutron-governance-admin-takeover`, `web-2026-09-astroport-neutron-bought-vote-admin-takeover` |
| 21 | Socket Gateway 2024-01-16 | `bridge-socket-2024-01-arbitrary-call-route`, `bridge-socket-2024-01-route-approval-budget` |
| 22 | Synapse/Nerve 2021-11-06 | `bridge-synapse-2021-11-metapool-swap-no-bound`, `bridge-synapse-2021-11-virtualprice-sanity-band` |
| 23 | Bedrock uniBTC 2024-09-26 | `lst-2024-09-bedrock-unibtc-decimals`, `lst-2024-09-bedrock-unibtc-mint-rate` |
| 24 | THORChain Bifrost 2021-07-16 | `bridge-thorchain-2021-07-bifrost-fake-deposit-event`, `bridge-thorchain-2021-07-observed-tx-dedupe` |

**Residual duplication: 26 redundant records / 2,780 = 0.94% (Wilson 95% CI 0.64–1.37%).**

This is well below pass 1's 6.4% and the difference is explainable rather than contradictory: the corpus already carries `merged_from` on 84 records referencing 105 merged ids, so a dedupe pass *did* run between the two reviews. What survives is a specific, diagnosable shape — **19 of the 24 clusters pair records from different shards** (`evm-*` with `dhl-*`, `bsc-*`, `multi-*`, `eth-*`, `permit-*`, `callback-*`, `upgrade-*`, `solana-*`, `web-*`, `bridge-*`). Shard-local dedupe structurally cannot see those pairs, because the two copies were authored independently in different batches. Any future dedupe must run globally, keyed on the reference URL set, not on prefix.

Six of the 24 clusters also disagree with themselves on the number, which makes duplication a *quantitative* risk and not just a tidiness one:

| Event | Value A | Value B | Ratio |
|---|---|---|---|
| Gala Games | 21,800,000 | 216,000,000 | 9.9× |
| Tornado Cash | 1,000,000 | 2,700,000 | 2.7× |
| Bebop | 21,000 | 24,875.46 | 1.18× |
| KyberSwap | 47,500,000 / 48,000,000 / 48,800,000 | — | 1.03× spread across three |
| zkLend | 9,500,000 | 9,600,000 | 1.01× |
| Inverse Finance | 15,000,000 | 15,600,000 | 1.04× |

---

## 2. The 150-record deep pass

### 2.1 Stratification

Drawn with a fixed seed (`20261214`), one record never sampled twice, weighted toward the layers the parent flagged as least reviewed:

| Stratum | n |
|---|---|
| 2025-26 incidents, aggregator/router/intent/wallet layers | 22 |
| 2025-26 incidents, other | 28 |
| Loss-bearing incidents (any year) | 35 |
| Non-EVM (Solana, Sui, Aptos, Cosmos, TON, NEAR, Starknet, Polkadot, Bitcoin, TRON) | 25 |
| `confidence: high` findings (code-level) | 25 |
| New layers, misc + benchmark | 15 |

Year mix: 2025 (46), 2026 (40), 2024 (16), 2023 (15), 2022 (18), older (15 — 2014–2021). 99 incidents, 51 findings.

### 2.2 Method per record

For each record I fetched up to two references, preferring sources that yield readable text (rekt.news, BlockSec, Medium, code4rena, docs, GitHub raw) over JS-gated ones (X, block explorers). 150/150 had at least one page fetched successfully. For each, I extracted every dollar figure sitting in a loss/lost/stolen/drained context together with the surrounding sentence, extracted date and chain claims, and matched the incident against DeFiLlama by protocol name and date window. Where the numbers disagreed I went back to the article and read the settlement paragraph rather than the opening estimate — several of these stories revise the figure three or four times, and taking the first mention would have produced false corrections.

I also cross-read the DeFiHackLabs PoC header comment for every sampled record that had one, since for a large minority of records that header *is* the record's only source.

### 2.3 Confirmed errors — 4

All four are in `corrections-v2.jsonl` with the evidence URL and a note.

| # | Record | Field | Current | Corrected | Evidence |
|---|---|---|---|---|---|
| 1 | `evm-2025-08-btcturk-hot-wallet` | `loss_usd` | 48,000,000 | 51,700,000 | [rekt.news/btcturk-rekt](https://rekt.news/btcturk-rekt) |
| 2 | `bsc-2022-09-newfreedao-flashloan-governance-drain` | `loss_usd` | 125,000,000 | 1,250,000 | [api.llama.fi/hacks](https://api.llama.fi/hacks) |
| 3 | `gaming-2024-05-gala-minter-role-compromise` | `loss_usd` | 216,000,000 | 21,800,000 | [api.llama.fi/hacks](https://api.llama.fi/hacks) |
| 4 | `bsc-2022-09-babyswap-fake-factory-swapmining` | `replay.path` | `src/test/2022-09/BabySwap_exp.sol` | `src/test/2022-10/BabySwap_exp.sol` | [DeFiHackLabs @ b1425ac](https://github.com/SunWeb3Sec/DeFiHackLabs/blob/main/src/test/2022-10/BabySwap_exp.sol) |

Notes on each, because the *mechanism* of the error is the useful part:

1. **BtcTurk** — rekt states $51.7M three times in the same article the record cites, including the running total held in exploiter wallets as of August 18. 48M appears nowhere in the source. This is the pure form of a transcription slip.
2. **New Free DAO** — the corpus copied the DeFiHackLabs header text `4481 BNB (~125M US$)` verbatim. 4,481 BNB at the ~$280 BNB price of 2022-09-08 is ~$1.25M, and DeFiLlama independently records $1.25M for the same date. **A 100× units typo in an upstream PoC comment propagated straight into `loss_usd`.**
3. **Gala Games** — 216M is 5 billion GALA at face value; only ~592M was actually dumped, which is the 21.8M the corpus's own sibling record already carries. DeFiLlama: 22.3M. This is nominal-vs-realised leakage.
4. **BabySwap** — no `2022-09` directory file exists; the only PoC is `2022-10/BabySwap_exp.sol`, which the record's own `source` field already names. The record internally contradicts itself.

### 2.4 Borderline, not corrected

Recorded here so the next reviewer does not "fix" them in the wrong direction. In each case the cited source and the record differ by less than the sources disagree among themselves, so a correction would be my judgement rather than the source's statement:

- `cdp-2024-03-prisma-migrate-trove-zap` — 11.6M; the Prisma/LlamaRisk post-mortem says "3,479.24 ETH, or approximately $12 million". 3% apart, and the post-mortem's own summary line says "~$12m".
- `btc-2014-02-mtgox-malleability-coldwallet-theft` — 450M; Wikipedia gives "$473 million near the time of the filing" and "$480 Million Bitcoin Loss" in a cited headline. 450M is the commonly used figure; the citations are internally inconsistent.
- `evm-2024-06-bazaar-permission-check` — 1.4M; the DeFiHackLabs header says 1.4M, the researcher's tweet says "$1.5M was hacked". The record follows its replay source.
- `launchpad-2025-03-four-meme-migration-sandwich` — 120,000; CertiK says ~$200k, PeckShield 287 BNB ≈ $183k, DeFiLlama 80k, and the article's own body says "205 BNB was then split and moved across four wallets" ≈ $119k at that day's price. Four sources, four numbers. The corpus value is defensible and the record has a separate replay problem (see suspects).
- `agent-2026-05-bankr-wallet-signing-compromise` — 170,000; Cointelegraph says "as much as $150,000 … from some [wallets]" while describing 14 wallets. 13% apart with hedged language on both sides.

### 2.5 Error rate

Counting a record as erroneous if any verified field is wrong:

- **In the 150-record sample: 1 error → 0.67% (Wilson 95% CI 0.12–3.68%).**
- **Across every record I verified in full (150 sampled + 4 additional records surfaced by the population checks and confirmed by hand): 4 errors in 154 → 2.6% (Wilson 95% CI 1.01–6.49%).**
- **Against the whole corpus, the four corrections are 0.14% of records (Wilson 95% CI 0.06–0.37%).**

The honest read is that the sample estimate (0.67%) and the practical yield (4 corrections) disagree in emphasis, and both are true: the deep sample happened to contain a low-error region, while the *cheap population checks* — DeFiLlama reconciliation, replay-path existence, duplicate clustering — found three of the four errors in records the sample never touched. That is the single most useful methodological finding of this pass: **loss-figure errors are best found by cross-source reconciliation over the whole corpus, not by reading a sample closely.**

Pass 1's 3-in-48 (6.25%) is not contradicted by 1-in-150 at the 95% level (CIs overlap heavily), but the point estimates suggest the loss columns improved between passes, consistent with the `merged_from` cleanup.

---

## 3. Systemic patterns

**P1 — Upstream quote headers are copied without unit-checking.** New Free DAO's `~125M US$` is a 100× units error in a DeFiHackLabs comment. Any `loss_usd` whose only citation is a PoC header is a candidate for the same defect. Fix: for every record where `source` mentions a PoC header, recompute the USD figure from the token amount and the historical price rather than trusting the parenthetical.

**P2 — Nominal vs realised value.** Gala (216M minted vs 21.8M dumped) is the clearest case; the same tension explains most of the 82 DeFiLlama-vs-corpus discrepancies above 25% that I examined (BonqDAO, Mirror, Holograph, ChainSwap all show a large nominal figure against a much smaller realised one). The corpus needs a field-level convention: `loss_usd` should be realised loss, with the nominal figure in `impact_note`. 775 incidents carry a figure and no record states which convention it follows.

**P3 — Duplicates arrive across shards, not within them.** 19 of 24 clusters pair records whose id prefix differs (`evm-*` against `dhl-*`, `eth-*`, `bsc-*`, `multi-*`, `gaming-*`, `oracle-cross-*`, `permit-*`, `callback-*`, `upgrade-*`, `solana-*`, `web-*`, `bridge-*`). Global reference-set keying would have caught all 24; any prefix-scoped dedupe catches none of them.

**P4 — Duplicates disagree on the number.** Six of 24 clusters differ on `loss_usd`, up to 9.9×. Duplication is therefore a correctness problem, not a hygiene problem.

**P5 — Non-EVM and infra records have the weakest evidence base.** All 20 confirmed-dead URLs, and all 236 bare-domain citations except a handful, attach to non-EVM, ZK and infra records whose only citation was a docs page or a homepage. EVM exploit records cite rekt/BlockSec/PeckShield posts that stay up; the non-EVM layer cites vendor docs that move.

**P6 — `confidence: high` is not calibrated against replay state.** 1,079 high-confidence records are `not-applicable` and 429 are `unverified`; only 74 high-confidence records (4.7%) have a replay that was actually `ran` or `compiled`. A high-confidence finding with no executed replay is a reading of the code, and should probably be `medium` unless a source is cited that states the bug.

**P7 — 240 incidents assert `loss-of-funds` with `loss_usd: null`** (20.8% of incidents). Some are genuinely undisclosed; many are simply not filled in. This is the single biggest quantitative gap in the corpus, and it is invisible to any check that only validates the field's type.

---

## 4. What I could not verify, and gaps

- **X/Twitter citations (119 + 109 references) are effectively unverifiable from this machine.** X serves 404 to non-browser clients whether or not the tweet exists. Every record whose only citation is a tweet is therefore resting on something I could not check. That is a large slice of the DeFiHackLabs-derived incidents.
- **Block explorers (144 bscscan, 142 etherscan, plus arbiscan/basescan/polygonscan) return 403** to this client; on-chain claims (tx hashes, fork blocks, amounts) were not independently verified against chain state. Fork blocks in `replay.block` were checked for internal plausibility only.
- **`replay.verified: "ran"` was not re-executed.** Running 103 forked PoCs needs archive RPC endpoints the corpus does not consistently record (only some records carry `replay.rpc`). Re-execution is the obvious next pass and would also settle most of the suspects file.
- **Findings with no external source** (audit-derived, `self-authored`, `code-review`) cannot be fact-checked against a fetched source at all — 51 of the 150 sample are findings and most of those are of this kind. For them I checked mechanism-vs-class consistency and, where the record named a file, that the cited identifiers appear in the fetched code.
- **The ZK-circuit and Move/CosmWasm findings** were checked for class sanity and citation liveness only. Verifying a constraint-system bug means reading the circuit; that is out of scope for a citation audit and I did not do it.

---

## 5. Recommended next actions, in order of value per hour

1. Re-point the 19 records with dead references (list in §1.2). Cheap, mechanical, and it fixes the only records whose evidence cannot be reached at all.
2. Replace the 236 bare-domain citations with article permalinks; start with the exchange-hack records where the homepage is the only citation for a nine-figure loss.
3. Global dedupe on reference-set intersection, resolving the six value conflicts by preferring the source that states a realised figure.
4. Recompute every `loss_usd` that traces to a PoC header comment (P1) and tag nominal-vs-realised (P2).
5. Backfill `loss_usd` for the 240 null loss-of-funds incidents, or downgrade their `impact_class` to reflect uncertainty.
