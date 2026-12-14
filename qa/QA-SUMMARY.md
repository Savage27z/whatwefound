# QA pass — what was checked, what changed, what remains doubtful

An independent fact-checker sampled 48 records stratified by source (12 DeFiHackLabs, 12 rekt/SlowMist/DeFiLlama, 12 Code4rena/Sherlock, 6 non-EVM, 6 low-confidence) and ran population checks over the whole corpus. Full artefacts: `qa-report.md`, `corrections.jsonl`, `suspects.md`, `quarantine.jsonl`, `repair-log.json`.

## Population checks (not sampled)

| check | result |
|---|---|
| DeFiHackLabs PoC paths exist in a fresh clone | 253/253 |
| Sherlock judging files resolve | 189/189 |
| Code4rena report pages resolve | 24/24 |
| distinct reference URLs fetched | 931 (18 × 404, 4 dead, rest live or bot-blocked but real) |
| incidents cross-checked against a live DeFiLlama `/hacks` pull (1,405 entries) | 248 matched, 32 differed >25%, of which **2 were corpus errors** |

## Corrections applied (all evidence-backed)

| record | field | was | now | source |
|---|---|---|---|---|
| `evm-2024-11-deltaprime-swapdebt-arbitrary-call` | loss_usd | $12,900 | **$4.75M** | DeltaPrime post-mortem, CertiK, DeFiLlama, PoC header |
| `evm-2025-04-impermax-flashloan-oracle` | loss_usd | $62,628 | **$300,000** | Verichains, QuillAudits, DeFiLlama |
| `evm-2024-03-woofi-price-key` | loss_usd | $85M | **$8.5M** | its own cited rekt article |
| `evm-2024-03-woofi-price-key` | chain | 4 chains | **arbitrum** | rekt + DeFiLlama |

## Structural repairs

- **Duplicate coverage collapsed**: clustering by protocol + month, then by content similarity, absorbed **56 records into 45 survivors** (matching the checker's independent estimate of ~58). Survivors record `merged_from` and, where sources disagree on money, the tag `loss-disputed-between-sources` plus every absorbed figure in `fix`. Nothing was averaged or silently picked.
- **6 records quarantined**, not deleted: `qa/quarantine.jsonl` holds the originals with a reason.
  - 3 were **class notes wearing a date** — the ERC-20 approve race, short-address calldata, and timestamp dependence dated to specific days and labelled `incident`. No such event occurred on those days.
  - 3 were already-caught duplicates of the same shape.
- **23 ids realigned** to the date each record carries (the checker found the id month wrong, the date right, in every case it examined).
- **4 dead references removed** (three Wikipedia articles that do not exist, one 404 on `docs.sui.io`).

## Still doubtful — read these with suspicion

The checker could not disprove but also could not source these, so they are marked rather than trusted:

- **18 dated records with documentation-only references**: `polkadot-2024-01…08` and the `sui-move-2024-*` / `sui-move-2025-01` family. Each claims a specific month but cites only `security.parity.io/top`, repo roots, `docs.sui.io` or `move-language.github.io`. The *content* is plausible class material; the framing as dated disclosures is not supported. Treat them as patterns, not events. They remain in the corpus because a documentation page is not strictly a fabrication — but if you need incident-grade data, filter them out (`tools/corpus.py find --text` won't do it; use `jq 'select(.id|test("^(polkadot-2024|sui-move)"))|.id' data/records.jsonl`).
- **`evm-2021-06-thorchain-router-internal-tx-memo`** conflates THORChain's 15 July (~$5M) and 22 July (~$8M) 2021 hacks: it carries the second hack's amount with the first's date. Its twin `cosmos-2021-07-thorchain-bifrost-router-override` is correct at $5M/15 July.
- **`evm-2024-03-woofi-price-key`** still has `attack_class: infra.key-compromise` although rekt describes a flash-loan price attack and DeFiLlama classifies it as oracle manipulation — its `root_cause` invents an admin key. Its sibling record describes the real sPMM manipulation. Prefer the sibling.

## Measured error rate

3 wrong out of 48 sampled (6.3%, Wilson 95% CI 2.1–16.8%), all three being loss figures on otherwise correct records; the sample deliberately over-weighted likely-bad records, so treat that as an upper bound on *figure* errors. No fabricated incident or invented PoC path survived the population checks.
