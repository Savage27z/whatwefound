# whatwefound

A machine-first knowledge base of Web3 exploits and reported bugs, built so an agent (or a human
auditor) can do three things with any single record:

1. **Recognise** the bug in code it has never seen.
2. **Reconstruct** the attack as an ordered, transaction-level sequence.
3. **Replay** it, or write the invariant and test that would have caught it.

Every record answers the same questions in the same order, so the corpus can be queried, filtered,
embedded and extended without a human in the loop. **Agents start at [AGENTS.md](AGENTS.md).**

**Current size:** 2,599 records (1,113 incidents, 1,486 findings) covering 103 attack classes
across 40+ chains, $101.2bn of recorded losses, 95 bounty programs, 77 Semgrep rules, 30 invariant
suites, 4 runnable Foundry harnesses, and 86 exploits replayed against live forks. Every one of
those numbers is computed by a tool in `tools/` — see [MANIFEST.md](MANIFEST.md) for the command
behind each and for the honest list of what is still weak.

## What's inside

| path | contents |
|---|---|
| `knowledge/records.jsonl` | the corpus: exploits and reported findings, one JSON object per line |
| `knowledge/audit-findings-index.jsonl.gz` | 23,625 indexed audit findings (title, description, PoC, recommendation, severity) from the public `Zaevlad/audit-findings-dataset`, with a heuristic class mapping |
| `knowledge/programs.jsonl` | 382 bounty programs — critical payout, reward ladder, submission channel, scope notes, and where to start |
| `knowledge/stats.json` | generated coverage counts |
| `patterns/` | 30 attack-class packs: shape → smells → grep → invariants → attack recipe → false positives |
| `detectors/semgrep/` | 77 Semgrep rules across 30 classes |
| `detectors/invariants/` | 30 Foundry invariant skeletons |
| `harness/` | 4 verified Foundry invariant-fuzzing projects (lending, ERC-4626, AMM, staking) with deliberate-bug demos |
| `manual/` | 19 documents: 14 protocol playbooks, 20 attack trees, triage discipline, property-first paragraphs, report craft |
| `intel/` | 7 field-note documents: hunter feeds with stated coverage limits, a property-driven audit harness, an OTP-bypass catalogue, a tool reference, and a verification checklist for findings you did not produce |
| `qa/` | the fact-check layer: report, applied corrections, quarantine, repair log |
| `reports/` | corpus report and a single-file browsable HTML index |
| `schema/` | the closed taxonomy, the vocabulary, and the JSON schema every record satisfies |
| `mcp/corpus_server.py` | the corpus as an MCP server (stdio or Streamable HTTP), so an autonomous engine's workers can query it as tools instead of shelling out |
| `tools/` | query, validate, normalise, merge, repair, report, ingest and `hunt.py` (turns the corpus into a goal graph for a live target) CLIs |
| `engine/` | **[docs/engine.md](docs/engine.md)** — the loop with an evidence standard: a SQLite goal graph plus a verifier that only calls a claim real when the *claimed fix* stops the exploit |
| `study/` | **[ARTEX studied](study/README.md)** — 1,600 lines of source reading on how an autonomous pentest engine actually works, how good it is, where its evidence model breaks on smart contracts, and what this repo does instead |

## Use it

```bash
python3 tools/corpus.py stats
python3 tools/corpus.py find --class oracle.spot-reserve-manipulation --chain ethereum --min-loss 1000000
python3 tools/corpus.py brief reentrancy.read-only logic.accounting-error
python3 tools/corpus.py show evm-2021-04-uranium-finance-k-check-scale-mismatch

python3 tools/programs.py --sort --min 100000
python3 tools/validate.py knowledge/records.jsonl
```

Open `reports/corpus.html` in a browser for a searchable index of every record.

## How it was built (and how far to trust it)

Records are derived from public post-mortems, bounty disclosures, contest reports, audit reports and
open PoC repositories; each record carries `confidence`, `source` and `references`. An independent
fact-checker then sampled and population-checked the merged corpus, producing the corrections in
`qa/` that have already been applied.

**No record has been executed end to end** — `replay.verified` is never `ran`. `MANIFEST.md` states
exactly what is verified how, and lists the known weak points. Treat the corpus as a map, not as
evidence.
