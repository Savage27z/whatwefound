# The hunt loop: how to run this corpus against a live target

A corpus on its own is a library. This is how it becomes a loop, and how that loop maps onto an
autonomous engine like ARTEX (goal graph → worker intents → facts → findings).

## Why the loop is not the hard part

Most hunting failures are not "we could not think of a bug". They are:

1. Nobody enumerated what usually breaks **in this kind of protocol**, so the audit followed the
   author's attention instead of the distribution of real losses.
2. Probes were run once, loosely, and their negative results were not written down, so the same
   ground was re-covered with less discipline.
3. A candidate was believed because it was plausible, and submitted without execution.

The corpus fixes (1) — it is the distribution. This loop fixes (2) and (3) by making every goal close
explicitly: confirmed with evidence, or excluded with a written reason.

## The four node kinds

| node | what it is | where it lives |
|---|---|---|
| **goal** | one attack class worth establishing or excluding for this target | `hunt/plan.json` → `goals[]` |
| **intent** | one concrete probe that advances a goal: a grep, an invariant, or a question | `goals[].intents[]` |
| **fact** | what running that probe actually produced | `hunt/verdicts.jsonl` |
| **finding** | a fact that survived verification and is reportable | `hunt/verdicts.jsonl` with `verdict: confirmed` |

`tools/hunt.py` generates the goal graph from the corpus, deterministically and offline:

```bash
python3 tools/hunt.py --target ./src --protocol-type lending,vault --chain ethereum --top 12 --out hunt/
./hunt/probes.sh            # the greps, ready to run from the target root
```

It ranks classes by how often they actually occur for that protocol type and chain, weighted by
recorded loss, and downweights structural classes (`design.*`, `infra.*`, `mev.*`) when the target is
source code, because a liquidity crisis or a key compromise cannot be settled by reading a contract.

Each goal carries its precedent record ids, the preconditions to confirm, the shape of the attack if
it is real, and the fix. That is enough for an agent — or a person — to work it without re-deriving
the class from scratch.

## Closing a goal

Write one line per goal you touched to `hunt/verdicts.jsonl`:

```json
{"class": "oracle.stale-price", "verdict": "confirmed", "evidence": "test/Hard.t.sol#testStalePrice, forge output pasted in report.md"}
{"class": "logic.fee-on-transfer", "verdict": "excluded", "reason": "deposit() credits the measured balance delta at Vault.sol:118"}
```

`verdict` is `confirmed` or `excluded`. A `confirmed` without `evidence` is not a confirmation — the
scorer will report it but `verified_only` will be false. Then:

```bash
python3 tools/hunt.py --out hunt/ --record hunt/verdicts.jsonl
```

which writes `hunt/verdict-summary.json` and, crucially, lists the goals that were **never run**. An
unrun goal is not an absence of the bug, and a run that leaves half its goals untouched has measured
nothing.

## Where this connects to ARTEX

ARTEX runs the loop as a service: a planner reads a graph and emits intents, workers claim them and
write facts back, findings are promoted out of facts, and steering is a high-priority fact inserted
mid-run. Its graph model is goal / intent / fact / finding — the same four things this document names.

The two systems are complements, not substitutes:

- **ARTEX has the runtime.** Workers, tool sandbox, browser, cost accounting, Postgres state, steering.
- **This repo has the memory.** 2,831 records with code-level root causes, detection recipes, invariants,
  precedents, and a scored benchmark that says whether a run was actually good.

An ARTEX-style engine pointed at Web3 targets without the second half re-derives every class from
model priors on each task and forgets what it learned between tasks. The corpus is that missing
indirection: the planner's candidate list, the worker's probe library, and the standard the verifier
holds a finding to.

Concretely, the interface is small:

1. **Seed**: run `tools/hunt.py` for the target's protocol type → the engine's initial goals.
2. **Steer**: any fact the run establishes that contradicts a corpus record (`the corpus says this class
   needs an unprotected init; here init is guarded at X`) is a correction candidate for `qa/`.
3. **Verify**: `intel/verifying-a-finding.md` is the acceptance test before a fact becomes a finding.
4. **Score**: `bench/score.py` measures the run against known-vulnerable and known-safe cases. A loop
   that finds bugs but cannot be scored is not improving.

## What is still missing

- **No runtime.** `hunt.py` plans and scores; it does not execute probes or call a model. Running the
  loop end to end needs either ARTEX or an agent driven by `PLAN.md`.
- **Probes are greps and natural-language invariants**, not compiled detectors. For a real engagement the
  `detectors/` tree is the middle layer between them.
- **Write-back is manual.** Nothing yet promotes a confirmed finding into `knowledge/records.jsonl` as a
  new record; that is a deliberate gap until there is a review step, because an unreviewed write-back
  is how a corpus starts poisoning itself.

## Close the loop: invariants, coverage, control

The planner chooses classes; three artifacts decide whether the engagement was complete.

- **Invariants** (`schema/invariants.json`, printed by `tools/preflight.py brief --protocol-type …`):
  the questions that decide if a number is safe — what bounds it when it can go negative, who can move
  it when it divides, what proves a claim was consumed when it pays once.
- **Coverage matrix** (`tools/preflight.py matrix|mark|gaps`): (route × class × identity), so the next
  probe is chosen by what is untested rather than by what feels interesting.
- **A control for every claim**: the same request showing the secure behaviour, plus an independent
  replay by an agent that only sees the reproduction steps. Findings that skip this get refuted later
  at the cost of the whole report's credibility.

