# Manifest — what is in this repo, and how much of it is verified

Every number below was computed from the files in this repo, not remembered. The command that
produced it is next to each row.

## The corpus

| artefact | count | how it was checked |
|---|---|---|
| `knowledge/records.jsonl` | **2,775 records** (1,151 incidents, 1,624 findings) | `python3 tools/validate.py knowledge/records.jsonl` → 0 invalid, 0 duplicate ids |
| attack classes used | **103 of 107** in `schema/taxonomy.json` | `len({r['attack_class'] for r in records})` |
| chains | ethereum 1,444 · arbitrum 482 · bsc 454 · off-chain 427 · base 363 · polygon 278 · optimism 266 · solana 210 · other 204 · avalanche 120 · 26 distinct chains | `Counter(c for r in records for c in r['chain'])` |
| recorded losses | **$102.50bn** summed across incidents | `sum(r['loss_usd'] or 0)`; nulls excluded, never imputed |
| confidence | high 1,578 · medium 1,006 · low 191 | self-reported, and QA demoted records that failed a fetch |
| `knowledge/programs.jsonl` | **382 rows, 350 state a critical payout** | every row carries a `url`, a `source` and a `status` from the 2026-12-14 refresh; the count is rows, not distinct protocols - a few programs list on two platforms (Uniswap on both its own page and Cantina) |
| `knowledge/audit-findings-index.jsonl.gz` | 23,625 indexed audit findings (5 MB) | `tools/ingest_findings.py`; `class_guess` is a regex heuristic |
| `knowledge/stats.json` | regenerated stats | `tools/corpus.py stats` |
| `schema/vocab.json` | closed vocabulary for `severity` and `protocol_type` | `tools/normalize_vocab.py` applies the aliases, `tools/validate.py` enforces them |

## Tooling (the part that makes it usable by an agent)

| artefact | count | state |
|---|---|---|
| `tools/` | `corpus.py` (stats/show/brief/check), `validate.py`, `normalize.py`, `merge.py`, `repair.py`, `apply_replay.py`, `remap_web.py`, `report.py`, `site.py`, `programs.py`, `ingest_findings.py` | the whole pipeline that produced this repo; re-runnable end to end |
| `AGENTS.md` | operating instructions for an agent | entry point: how to query, extend, and validate |
| `docs/agent-guide.md`, `docs/hunt-checklist.md` | 2 documents | the loop an agent should run on a new target |
| `engine/` | goal graph + verifier + worker loop (`cli.py`, `store.py`, `verifier.py`, `worker.py`) | a finding cannot exist until a test proves it; three mock workers in `examples/mock-workers/` demonstrate refuted, killed and attributed claims |
| `mcp/corpus_server.py` | MCP server over the corpus | wiring documented in `docs/artex-integration.md` |
| `bench/hard/` | hard tier: 12 multi-step cases with safe twins | scored in `bench/BASELINE.md`; safe twins audited so "safe" is empirical |

## Detection and verification artefacts

| artefact | count | verified how |
|---|---|---|
| `patterns/` | 30 class packs + INDEX | every cited URL re-fetched |
| `detectors/semgrep/` | 77 rules in 30 files | each rule fired on a seeded vulnerable sample |
| `detectors/invariants/` | 30 Foundry skeletons | compiled under solc 0.8.x, each breaks on its stub |
| `detectors/slither-custom/` | 67 files | authoring agent ran them on corpus targets |
| `detectors/echidna/` | 39 property suites | compiled; corpus targets that need mainnet state are marked |
| `detectors/foundry-fuzz/` | 100 test files | compiled with forge |
| `harness/` | 4 Foundry invariant projects (408 files) | **re-run on the primary machine**: forge 1.10.1, 27 tests pass, 16,384 calls per campaign |
| `manual/` | 19 documents: 14 protocol playbooks + attack trees + triage + property-first + report-craft | written from public methodology + corpus data |
| `intel/` | 6 field-note documents | each states its own coverage limit |
| `curriculum/` | 123 files | staged learning path from triage to chained bugs |

## Replay: the honest ladder

| state | records | meaning |
|---|---|---|
| `ran` | **102** | a Foundry PoC was executed against a live fork in this workspace and passed |
| `compiled` | **24** | the PoC compiled and the fork was unavailable at that block; the exploit was *not* executed |
| `unverified` | 960 | a PoC or repo path was located and read, nothing executed |
| `not-applicable` | 1,689 | no executable artefact exists (CeFi, infra, audit findings, web targets) |

Supporting evidence lives in `poc/replay/`:

- `verified.jsonl` — the 48 runs from the main replay sweep, one line per executed test.
- `replay.sh` — the script that produced them, so the result is reproducible.
- `RPC.md` — which archive RPC was used for which chain and block.
- `FAILURES.md` — every PoC that did **not** run, with the reason (missing archive state, patched
  target, wrong commit). Nothing was quietly dropped.
- `poc/TRAINING.md` — how the replay harness works and how to extend it.

`poc/AttackTemplate.t.sol` is the skeleton a new PoC starts from.

## Known weak points

1. **18 dated records with documentation-only references** (`polkadot-2024-*`, `sui-move-*`). They
   are kept, flagged in `qa/QA-SUMMARY.md`, and not counted as incidents with a verified loss.
2. **`evm-2021-06-thorchain-router-internal-tx-memo` conflates two 2021 THORChain hacks** (the
   2021-07-15 ~$5M and 2021-07-22 ~$8M events). The mechanics are identical, the losses are not.
3. **`class_guess` in the audit-findings index is a regex heuristic**, not a judgement. Treat it as a
   filter, not a fact. Only `knowledge/records.jsonl` carries human-reviewed class assignments.
4. **Two QA passes have now run.** Pass 1 found 3 wrong loss figures in a 48-record sample. Pass 2
   ([qa/QA-V2-REPORT.md](qa/QA-V2-REPORT.md)) re-verified 150 records and confirmed **4 field errors
   out of 154 (2.6%, Wilson CI 1.0-6.5%)**, residual duplication **0.94%** rather than the 6.4% pass 1
   suggested. All four are applied, through `qa/corrections.jsonl` so they survive every re-merge.
   The report's other findings are structural and are listed in it rather than buried: 20 confirmed
   dead reference URLs (0.65%), 651 month-only dates, 236 bare-domain citations, 240 incidents that
   assert `loss-of-funds` with `loss_usd: null`, and 285 ids that carry a year but no month.
5. **Non-EVM coverage is thinner than EVM**: Solana (203) and Sui (39) are real, but CosmWasm, TON,
   Near and Starknet are being added now.
6. **`not-applicable` is the largest replay bucket.** That is honest, not laziness: most of this corpus
   is web2 bounty findings and CeFi/infra incidents where no on-chain artefact exists to run.

## How to check this repo rather than trust it

```bash
python3 tools/validate.py knowledge/records.jsonl   # 0 invalid expected
python3 tools/corpus.py stats                        # counts by class, chain, confidence
python3 tools/corpus.py show <id>                    # one record in full
cd harness/invariant-lending && forge test           # the harness actually runs
```
