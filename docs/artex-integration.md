# Wiring this corpus into an autonomous engine (ARTEX)

[ARTEX](https://github.com/BaaRai/ARTEX) is a self-hosted, model-agnostic autonomous pentest engine:
a planner splits a goal into intents, workers execute them with real tools, and findings come back
bound to the evidence that proves them. Its graph is `goal / intent / fact / finding / hint` with
lineage edges and anchors to assets, and it carries a recording MITM proxy, a browser, per-intent
provider routing, budgets, and a retester that re-runs a finding later.

That is the runtime this repo does not have. What this repo has that ARTEX starts cold on every task is
the memory: 2,814 records with code-level root causes, preconditions, attack steps, detection recipes,
and a scored benchmark that says whether a run was any good.

Three ways to join them, cheapest first.

## 1. As a skill (five minutes, no code)

ARTEX loads skills from `/app/skills` (bind-mount a host directory, or `docker cp` into the volume).
A skill is a folder with a `SKILL.md`. Copy `docs/hunt-loop.md` plus a short `SKILL.md` that says:

```markdown
---
name: web3-corpus
description: Use before auditing any Web3/EVM/DeFi target. Retrieve the attack classes that
  actually occur for this protocol type, work them as goals, and verify before reporting.
---
1. Run `python3 tools/hunt.py --target <target> --protocol-type <types> --chain <chain> --out hunt/`
2. Work `hunt/PLAN.md` goals in priority order. Each goal carries precedents, preconditions and probes.
3. Run `hunt/probes.sh` from the target root. A grep hit is a candidate, not a finding.
4. Before promoting anything, apply `intel/verifying-a-finding.md`: read every writer of the
   dependent state, re-derive the number both ways, execute something or label it a hypothesis.
5. Close every goal in `hunt/verdicts.jsonl` as confirmed-with-evidence or excluded-with-reason.
6. `python3 tools/hunt.py --out hunt/ --record hunt/verdicts.jsonl` reports goals never run.
```

This works today and costs nothing. Its weakness is that the worker has to run shell commands to
query the corpus, which is clumsy inside an intent loop.

## 2. As an MCP server (the proper integration)

`mcp/corpus_server.py` speaks the Model Context Protocol over stdio, and over Streamable HTTP when
started with `--http <port>`. Registered as an MCP server in ARTEX's system settings (local stdio, or
remote HTTP/SSE), every worker gets five tools without shelling out:

| tool | what a worker asks | why it matters in a loop |
|---|---|---|
| `corpus_plan` | which classes are worth testing on a lending protocol on Ethereum, ranked | turns the target's protocol type into the planner's first goals |
| `corpus_search` | free text + class/chain/protocol/loss filters | "have we seen this exact shape before" |
| `corpus_get` | one record in full | preconditions and attack steps as context, not vibes |
| `corpus_probes` | the greps, invariants, questions for one class | the worker gets a concrete experiment, not a topic |
| `corpus_stats` | coverage counts | lets the engine tell "no precedent" from "well evidenced" |

```bash
python3 mcp/corpus_server.py                 # stdio
python3 mcp/corpus_server.py --http 8931     # remote: POST JSON-RPC, GET /health
```

Zero dependencies, Python 3 standard library only, so it runs in a container next to the engine
without adding an image layer.

## 3. As a goal seeder (write a small adapter)

The most valuable seam, and not built yet: when ARTEX creates a task, POST the target's scope and then
insert the first intents from `corpus_plan` rather than letting the planner start from model priors.
The corpus already returns everything an intent needs — precedent ids, preconditions, and a probe.

Two related flows, also unbuilt:

- **Findings → corpus.** A confirmed finding with a POE level and a retest is exactly the shape of a
  record in `knowledge/records.jsonl`. Nothing should write back automatically: an unreviewed
  write-back is how a corpus poisons itself. A reviewed batch (human or a QA pass) is the right cadence.
- **Corpus → detectors.** The middle layer between a grep probe and a compiled detector is
  `detectors/` (77 Semgrep rules, 30 invariant suites, Slither and Echidna packs). An ARTEX worker with
  Foundry in its sandbox can run those directly instead of hand-writing a test per intent.

## The honest mismatch

ARTEX is aimed at HTTP-shaped targets: it records request/response traffic, keeps a browser, and its
evidence model is bound to those artefacts. This corpus is mostly EVM. So:

- **Fit today**: `web.*` classes and the 426 off-chain records — IDOR, SSRF, JWT, OAuth, cache
  poisoning, request smuggling, business logic, OTP bypass. That is a real corpus for a web engagement
  and it is where an ARTEX run benefits immediately.
- **Fit with work**: the EVM records need a worker pack that can compile and fork — Foundry, an archive
  RPC, `detectors/`. `poc/replay/` already shows the shape of that.
- **Poor fit**: the `design.*`, `infra.*` and `mev.*` records are system properties. They are useful to
  a human deciding whether to even take an engagement; an intent loop cannot settle them.
