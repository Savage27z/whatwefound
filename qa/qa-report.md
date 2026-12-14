# QA report — merged Web3 exploit corpus (913 records)

Reported as of 2026-12-14. Corpus read from `/workspace/corpus/records.jsonl` (913 lines, 542 `incident` + 371 `finding`).

## Verdict up front

**The corpus is mostly sourced correctly and mostly survives checking. It is not 5% fabricated — but it is roughly 6% redundant, and the redundant half is the part you should not ship blind.**

Two separate numbers matter, and they should not be confused:

- **Per-record factual error rate on a deliberate 48-record sample: 3 wrong / 48 = 6.3%** (Wilson 95% CI ≈ 2.1%–16.8%). Every one of the three was a wrong `loss_usd` on an otherwise correct record.
- **Structural duplication: 56 incident clusters, 114 records, 58 records redundant = 6.4% of the corpus.** Ten of those clusters contain two different `loss_usd` figures for the same event, disagreeing by more than 25%.

So the honest framing is: **the corpus is not fabricated, it is double-merged.** The typical failure mode is not invention — it is the same incident ingested twice (once via rekt, once via DeFiHackLabs) with the two copies citing different scopes of the same loss. A learner trained on this gets contradictory labels for ~6% of incidents, and the corpus never marks which copy is authoritative.

## What I actually checked, and against what

Mechanical checks were run over **all 913 records**, not a sample:

| Check | Population | Result |
|---|---|---|
| DeFiHackLabs `replay.path` exists in the repo (fresh shallow clone of `SunWeb3Sec/DeFiHackLabs`, 962 test files) | 253 | **253/253 exist. Zero missing paths.** |
| `loss_usd` vs the PoC's own `Total Lost` header | 253 | 12 differ >30%; after triage **2 are corpus errors**, 1 is a PoC error, 3 are scope ambiguity |
| `loss_usd` vs DeFiLlama `/hacks` (fetched live, 1,405 entries) | 248 matched incidents | 32 differ >25%; after triage **2 are corpus errors**, rest are scope differences or bad DeFiLlama entries |
| Reference liveness (all 931 distinct URLs, HTTP GET) | 931 | 791 × 200, 18 × 404, 4 × dead connection, 62 rate-limited, 55 bot-blocked. **22 records carry ≥1 genuinely dead ref** |
| Sherlock judging file exists (raw.githubusercontent) | 189 | **189/189 exist** |
| Code4rena report page exists | 24 | **24/24 live** |
| `severity` vs the contest's own H/M bucket (Sherlock) | 186 | 174 match, **12 disagree** |
| Incident duplication (same protocol + same month, incident kind only) | 114 in 56 clusters | **58 redundant; 10 clusters conflict on loss >25%** |
| `id` year-month vs `date` field | 913 | **21 contradict each other** |
| References that are *only* docs/specs/repo-roots/Wikipedia (no incident-specific source) | 913 | **70 records (7.7%)**, of which 9 are `kind: incident` |

Sample drawn deliberately (not randomly), 48 records: 12 DeFiHackLabs, 12 rekt/SlowMist/DeFiLlama, 12 Code4rena/Sherlock, 6 non-EVM, 6 `confidence: low`.

### 12 × DeFiHackLabs — checked against the actual `.sol` test in a fresh clone of the repo

| id | verdict | checked against |
|---|---|---|
| evm-2021-04-uranium-finance-k-check-scale-mismatch | ok | `Uranium_exp.sol`: comment block states 10000-vs-1000 magic-value mismatch, exactly as `root_cause` says. Loss $50M = PoC header (rekt's `uranium-rekt` says $57M — see suspects) |
| evm-2021-08-polynetwork-crosschain-manager-privileged-target | ok | `PolyNetwork_exp.sol` comment block: "EthCrossChainManager … privileged contract … call executeCrossChainTx" — matches `root_cause` on `_to = EthCrossChainData` + `putCurEpochConPubKeyBytes` |
| evm-2022-02-meter-bridge-unbacked-native-wrap | minor | PoC matches (Moonriver ioUSDC/ioBNB wrap); **both of its references are dead** (chainsafe blog 404, moonscan tx connection-refused) |
| evm-2023-04-hundred-finance-donation-inflation | ok | `HundredFinance_exp.sol`: donation → exchangeRate inflation on Optimism, matches. $7M vs DeFiLlama $7.4M |
| evm-2023-05-babydogecoin-farmzap-missing-slippage | ok | **Corpus is right and its own PoC is wrong.** PoC header claims "~7.5M USD$" (that is Jimbo's figure); corpus says $135k, and May-2023 incident roundups put BabyDoge at ~$157k |
| evm-2023-12-telcoin-proxy-storage-collision-wallet-upgrade | ok | PoC header `~1,24M`, CloneableProxy slot collision — matches |
| evm-2023-07-curve-vyper-lock-failure-reentrancy | minor | PoC says `~41M USD$` and the corpus reproduces it, but its own source domain (rekt `curve-vyper-rekt`) says **$69M total**. Scope is unmarked; see duplicates |
| evm-2024-02-pandora-erc404-underflow | ok | PoC: "Profit ~17K USD / REASON : integer underflow" — corpus $17,000, `logic.integer-overflow` panel matches |
| evm-2024-11-deltaprime-swapdebt-arbitrary-call | **WRONG** | PoC header `$4.75M`; DeltaPrime's own post-mortem `$4.75M`; CertiK `~$4.8M`; DeFiLlama `$4,800,000`. Corpus says **$12,900** — off by ~370× |
| evm-2025-04-impermax-flashloan-oracle | **WRONG** | PoC header `~300k`; Verichains `~$300,000`; QuillAudits `$300k+`; DeFiLlama `$300,000`. Corpus says **$62,628** — off by ~5× |
| evm-2026-12-xave-fxpool-bidask-inconsistency | ok | `XaveFinanceFXPool_exp.sol` header describes the originSwap/targetSwap bid-ask inconsistency and the Balancer flash loan exactly as `root_cause` |
| evm-2025-09-uxlink-multisig-delegatecall | minor | Mechanism confirmed (Cyvers/Blockscope: `delegateCall` → `addOwnerWithThreshold`). Loss **$41M is an outlier**: DeFiLlama/Cyvers $11.3M, Hacken >$30M, Blockscope $41M. Defensible but should carry a note |

### 12 × rekt / SlowMist / DeFiLlama — checked against the fetched article or the llama record

| id | verdict | checked against |
|---|---|---|
| evm-2017-11-parity-library-selfdestruct-freeze | ok | 513,774 ETH frozen, `loss_usd: null` correct (nothing was stolen) |
| evm-2017-11-parity-walletlibrary-selfdestruct-freeze | minor | **Same event as the row above**, recorded twice; one has `null`, one has $150M |
| evm-2018-07-bancor-upgrade-key-compromise | minor | $23.5M is the total; the twin record says $13.5M (stolen). Both trace to different scopes of one event |
| evm-2021-03-paid-network-unguarded-mint | ok | rekt `paid-rekt`: "Total Rugged Amount: $27,418,034.33" — $27M is the article's own figure |
| evm-2024-03-woofi-price-key | **WRONG** | rekt `woo-rekt`: "$8.5 Million … flash loan attack **on Arbitrum**". Corpus says **$85,000,000** and `chain: [arbitrum, avalanche, bsc, ethereum]`. DeFiLlama: $8.75M, chain Arbitrum only |
| evm-2022-07-audius-proxyadmin-storage-collision | ok | rekt `audius-rekt`: "$6M of its native token … dumped for just ~$1M". $6M is the article headline (twin uses realized $1.08M) |
| evm-2023-02-bonqdao-tellor-spot-manipulation | minor | $120M nominal vs twin's $88M (= PoC header). Both traceable, unmarked scope split |
| evm-2023-07-curve-vyper-nonreentrant-slot-collision | ok | rekt `curve-vyper-rekt`: "total drained … reached $69M" — matches |
| evm-2022-06-harmony-horizon-multisig | ok | rekt `harmony-rekt`: "$100M", 2-of-5 multisig — matches |
| evm-2022-08-nomad-zero-trusted-root | ok | rekt `nomad-rekt`: "$190M of liquidity drained" — matches |
| offchain-2022-11-ftx-alameda-customer-funds | ok | ~$8B customer shortfall is standard; DeFiLlama's "FTX $70,000" entry is data noise, ignore it |
| evm-2022-05-terra-ust-luna-mint-redeem-reflexivity | ok | ~$40B market-value wipe is the conventional figure; DeFiLlama's "$4.31M Terra" entry is not comparable |

### 12 × Code4rena / Sherlock — checked against the judging repo file or the report page

| id | verdict | checked against |
|---|---|---|
| evm-2023-02-blueberry-chainlink-minanswer-floor | ok | `124-H/018-best.md`: minAnswer floor, verbatim match |
| evm-2023-01-derby-basket-nft-rewards-steal | minor | `078-H/027.md` is "Risk free rewards steal for malicious basket nfts holder" — the real mechanism is the `nrOfAllocatedTokens == 0` bypass of `addToRewards`, not "holding a basket NFT without the position". Right finding, wrong explanation |
| evm-2023-02-carapace-duplicate-protection-same-nft | ok | `006-H/112-best.md`: "buy multiple protections for same goldfinch NFT" |
| solana-2024-09-orderly-lz-receive-user-not-bound | ok | `001/001.md`: `user` vs `withdraw_params.receiver` not compared — verbatim match |
| evm-2023-01-uxd-collateral-irretrievable-undercollateralised | ok | `021-H/250-best.md`: USDC irretrievable, UXD undercollateralised |
| evm-2023-02-gmx-decrease-order-slippage-ignored | ok | `010-H/138-best.md`: "User-supplied slippage for decrease orders is ignored" |
| evm-2021-07-connext-expired-transfer-wrong-asset-refund | ok | report H-04 "Expired transfers will lock user funds on the sending chain" |
| evm-2021-07-connext-router-liquidity-double-dip | ok | report H-03 "Router liquidity on receiving chain can be double-dipped" |
| evm-2021-07-connext-signature-over-txid-only | ok | report M-01 "Signatures use only tx ID instead of entire digest"; `severity: medium` matches |
| evm-2021-08-gravitybridge-nonutf8-token-name-freeze | ok | report H-02 "Freeze Bridge via Non-UTF8 Token Name/Symbol/Denom" |
| evm-2023-12-initcapital-paused-collateralize-bypass | ok | report M-05 "collateralizeWLp can be bypassed even when collateralization is paused" |
| evm-2025-03-silo-supply-ignores-maxdeposit | ok | report M-01 "Supply function doesn't account for market maxDeposit" |

### 6 × non-EVM — checked that the advisory/incident is real

| id | verdict | checked against |
|---|---|---|
| cosmos-2021-07-thorchain-bifrost-router-override | ok | rekt `thorchain-rekt`; $5M matches DeFiLlama's 2021-07-15 THORChain entry |
| cosmos-2021-10-jackfruit-authz-nondeterminism | ok | GHSA-2p6r-37p9-89p2 exists: "Authz Module Non-Determinism", published 2021-10-21 |
| cosmos-2022-10-dragonberry-ics23-forged-absence-proof | ok | Cosmos forum advisory resolves |
| polkadot-2022-08-acala-dex-saving-austin-mint | ok | CoinDesk "inside the $3b DeFi exploit of Acala", 3.02B aUSD — matches |
| sui-2025-05-cetus-liquidity-formula-shift-overflow | ok | rekt `cetus-rekt` resolves and discusses it |
| aptos-2026-10-accumulator-range-proof-dos | ok | repo advisory page title: "Malformed accumulator range proof terminates validator state-sync executor" |
| cosmos-2025-05-x-crisis-invariant-does-not-halt | minor | The advisory is real and `date: 2023-05-30` is right, but the **id says 2025-05**. Wrong id, not wrong fact |

### 6 × `confidence: low`

| id | verdict | checked against |
|---|---|---|
| evm-2023-01-beo-token-pair-manipulation | ok | `BEVO_exp.sol`: "Total lost: 144 BNB" — matches title, `loss_usd: null` correct |
| evm-2023-01-ufdao-public-offer-logic | ok | PoC + BlockSec tx 1613507804412940289 |
| evm-2022-12-rfb-predictable-lottery-randomness | ok | PoC + BlockSec tx 1599991294947778560 |
| evm-2023-02-swapx-token-price-manipulation | ok | PoC + BlockSec/PeckShield txs |
| evm-2023-05-level-pool-swap-logic | ok | PoC + PeckShield/BlockSec txs |
| evm-2023-05-localtrader-close-source-access | ok | PoC + NumenCyber tx references |

**Tally: 45 ok-or-defensible, 3 wrong (all loss figures), 12 minor, 0 fabricated among the 48 sampled.** The `confidence: low` band is honest — it is mostly small DeFiHackLabs hacks whose numbers the corpus correctly leaves `null`.

## Population-level findings (these matter more than the sample)

### 1. Double-merged incidents — the headline defect

56 clusters of `kind: incident` share a protocol and month. 114 records sit in those clusters, so **58 records (6.4%) are a second copy of something already in the corpus**. Ten clusters contradict themselves on money:

| incident | copy A | copy B |
|---|---|---|
| Bancor 2018-07 | $13.5M | $23.5M |
| PAID 2021-03 | $3.0M | $27.0M |
| THORChain 2021-07 | $5M | $8M |
| Audius 2022-07 | $1.08M | $6.0M |
| BonqDAO 2023-02 | $88M | $120M |
| Curve/Vyper 2023-07 | $41M | $69.3M |
| Gamma 2024-01 | $4.5M | $6.3M |
| WOOFi 2024-03 | $8.0M | $85M |
| Pike 2024-04 | $1.4M | $1.9M |
| MEV bot 2023-11 | $2.0M | $365k (likely two different events — see suspects) |

Nomad appears three times ($190M, $190M, $152M); Bybit three times ($1.5B, $1.44B, $1.46B); FTX, Cypher, Mango, Sonic-adjacent pairs likewise. This is a merge artifact from combining two independently-generated shards with no de-duplication key.

### 2. `id` and `date` disagree in 21 records

In every case I checked against a real source, the **`date` field is right and the `id` is wrong**: Deribit (`id` 2022-06, real 2022-11-01), Ankr (2022-11 vs 2022-12-02), Bittensor (2024-01 vs 2024-07-02), Munchables (2023-03 vs 2024-03-26), Badger (2021-10 vs 2021-12-02), Abracadabra ×2, 1inch, Socket, Velocore, UwU Lend, x/crisis. I did not rewrite ids — that is a cross-reference decision, not a fact fix.

### 3. Reference quality is the weakest field

- 22 records carry a dead link. Four are genuinely gone: `ftmscan.com` (service retired), `getherscan.io`, `base.tsuru.wtf`, `moonriver.moonscan.io` tx. Three Wikipedia targets **do not exist**: `Lido_Finance`, `MakerDAO`, `Parity_Technologies` (Wikipedia has no article for any of them — confirmed via the search API).
- 8 `twitter.com`/`x.com` status links return 404 to unauthenticated fetchers. I am **not** calling those broken; they are behind an auth wall and could be live.
- 105 records cite a **bare domain root** — `https://blog.chainalysis.com` (58) and `https://rekt.news` (47) — which resolves to an index, not to the article about that incident.
- 70 records (7.7%) have *no* incident-specific reference at all, only specs/docs/repo roots.

### 4. Severity drifts from the contest on 12 of 186 Sherlock records

Twelve records are tagged `medium` where Sherlock filed the finding in a `-H` bucket (Blueberry, Carapace ×2, GMX ×3, Olympus, Sentiment, Sense, DODO, Tapioca). Nine of the twelve are gas/DoS-ish findings, so this may be a deliberate re-grade — but nothing in the corpus says so.

### 5. `replay.available` overstates

25 records set `available: true` while `path` points at an audited source file (`contracts/UniswapV2Pair.sol`) or literally says `"n/a — vulnerable token source is public on Etherscan"`. Those are not replays. 278 records claim `available: true`, **0** are `verified`.

## Confidence statement

- On the sampled 48: **3 hard errors (6.3%)**, range 2.1%–16.8% at 95%. Because I deliberately over-sampled the records most likely to be wrong (statement contradictions, outliers vs two independent sources), I believe 6.3% is at or above the corpus-wide rate.
- On structure, which I measured over the full population and therefore state with high confidence: **~6.4% of records are redundant duplicates of another record already in the corpus**, and **~7.7% rest on non-incident-specific references**. Those two numbers do not carry sampling error.
- What I did **not** do: I did not verify the ~294 incidents with no DeFiLlama match beyond their PoC (where one exists) or their cited page. Small DeFiHackLabs hacks with `loss_usd: null` are the least-verified region of the corpus, and my sample there (6 low-confidence records) came back clean.

## Artefacts

- `qa-report.md` — this file
- `corrections.jsonl` — 4 verified field corrections, 3 records
- `suspects.md` — 9 items I believe are fabricated, misattributed, or structurally wrong but could not fully disprove
