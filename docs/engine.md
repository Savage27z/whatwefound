# `engine/` — the loop, with an evidence standard for smart contracts

Two components, both small and both runnable offline:

- `engine/store.py` — the goal graph in SQLite: `goal / intent / fact / finding` plus `spawns`,
  `derived_from`, `yields`, `proves` edges. A hunt is resumable by someone who is not you and
  inspectable with `sqlite3 hunt/hunt.db`.
- `engine/verifier.py` — decides whether a claim is real by execution, and refuses to attribute a
  defect to a class the evidence does not support.
- `engine/cli.py` — `init / plan / next / verify / report / score`.

## Why the verifier is the whole point

A web pentest engine proves a bug by showing that a quoted string appears in a captured response.
That is the right standard for an HTTP target and the wrong one here, for three reasons: smart-contract
bugs are arithmetic and ordering, not payloads; a capture proves a response happened, not why; and an
LLM can quote a string from a response it also wrote.

So the standard here is **differential execution**, in four steps, each machine-decided:

| step | question | decided by |
|---|---|---|
| 1 | does the exploit reproduce against the target as written? | the test must FAIL |
| 2 | does it stop when the defect is removed? | the same test must PASS on a counterfactual |
| 3 | is the counterfactual **the fix you claimed**? | only then is the class attributed |
| 4 | which function's reachability does the exploit depend on? | guard-mutation search |

That gives an honest ladder instead of a boolean:

| POE | meaning | reportable |
|---|---|---|
| 4 | `attributed` — the exploit stops when the claimed fix is applied, and only then | yes, under that class |
| 3 | `differential-unattributed` / `localized` / `patch-does-not-fix` — a real defect, but the claimed class is not established | no: fix the claim or the class first |
| 2 | `exploit-only` — demonstrated, cause not proven | as a spike |
| 1 | static claim | never |
| 0 | `not-reproduced` — the test passes on the target | never; this is the false positive being killed |

### The step-3 distinction is the one that matters

The benchmark produced a concrete example. A `decimal-mismatch` case has an 18-decimal feed read
through a hardcoded `1e10` scale, *and* it reads `latestRoundData()` without a freshness check. Two
claims are therefore both "true" against the same exploit test:

```
$ verifier --target <case> --test test/Invariant.t.sol --patch decimal-fix.patch
attributed  POE 4        # the claimed fix stops the exploit

$ verifier --target <case> --test test/Invariant.t.sol --patch stale-fix.patch
patch-does-not-fix  POE 3   # a real second defect, but not the one this test exercises
```

Without step 3, both come back "verified", and the hunter submits a stale-price report that triage
closes as informational on a contract whose decimals are the actual problem. The gate is one `apply`
and one `forge test`.

### Step 4 for when you have no patch

`--localize` inserts `revert()` at the top of each externally callable function in turn and keeps the
one whose unreachability flips the test. On the stale-oracle case it names `price()` in under three
seconds, which is most of what a reviewer needs in order to trust the claim's location while the
reporter writes an accurate fix.

## The loop, concretely

```bash
python3 engine/cli.py init  --task vault-01 --target ./src --protocol-type vault --chain ethereum
python3 engine/cli.py plan  --task vault-01 --top 12     # goals from the corpus, ranked by real losses
python3 engine/cli.py next  --task vault-01              # the open intents, highest priority first
python3 engine/cli.py verify --task vault-01 --class oracle.stale-price \
        --title "price() ignores updatedAt" --test test/Exploit.t.sol --patch fixes/stale.patch
python3 engine/cli.py report --task vault-01
```

`plan` ranks classes by how often they occur for that protocol type and chain, weighted by recorded
loss, and attaches the probes the corpus already stores (greps, invariants, questions) as intents.
`report` prints the findings **and the goals that were never closed**, because an unrun goal is not an
absence of the bug — the same failure that makes a half-finished audit look clean.

## What is deliberately not here

- **No model call.** The engine plans, stores and verifies; it does not hypothesise. Wire an agent (or
  an engine like ARTEX) to the `verify` verb and it inherits the gate.
- **No automatic patch synthesis.** The claimed fix is supplied. Generating it is the interesting
  research step and also the step where a system starts grading its own homework.
- **No automatic write-back into `knowledge/records.jsonl`.** A confirmed finding is worth adding, but
  through a review, or the corpus starts poisoning itself.

## Checked on this machine

```
verifier --against <patched twin>   -> poe 3, differential-unattributed
verifier --patch  <decimal fix>     -> poe 4, attributed
verifier --patch  <stale fix>       -> poe 3, patch-does-not-fix
verifier --localize                 -> poe 3, localized to price()
verifier --target <safe twin>       -> poe 0, not-reproduced
cli init/plan/next/verify/report    -> 6 goals, 36 intents, 1 POE 4 finding, 5 unclosed goals
```

---

## The worker: how the loop runs without a person in it

`engine/worker.py` is the missing piece between planning and reporting. It takes the open intents,
hands one at a time to **whatever brain you give it**, and then does the only thing that matters — it
verifies the answer before a finding is allowed to exist.

The brain is any command that reads a prompt on stdin and prints JSON:

```bash
python3 engine/worker.py --task vault-01 --cmd 'my-agent.sh' --max 5
python3 engine/worker.py --task vault-01 --cmd 'llm --model x --prompt-file {prompt}'
```

The engine contains no model on purpose. Wire it to an agent, a CLI model, or an ARTEX worker and the
verification gate comes for free.

### What it accepts, and what it throws away

The worker either writes a test that fails because the exploit works, or says it could not. Three
outcomes, demonstrated end to end with the mock workers in `examples/mock-workers/`:

```
$ engine/worker.py --cmd 'sh examples/mock-workers/refuter.sh' --max 1
[oracle.stale-price] refuted: the market reads one feed and both legs use the same price...

$ engine/worker.py --cmd 'sh examples/mock-workers/bluffer.sh' --max 1
[oracle.stale-price] localized POE 3
accepted 0, killed 1

$ engine/worker.py --cmd 'sh examples/mock-workers/claimant.sh' --max 1
[oracle.decimal-mismatch] attributed POE 4
accepted 1, killed 0
```

The middle line is the important one. The bluffer described a plausible bug, and the engine found a
real defect in the gap it pointed at — but could not attribute it to the class claimed, so it was
killed rather than forwarded. **A killed claim costs one verification run, not a submission and not a
reputation.** That is the whole reason the loop is worth automating: the expensive failure in a bounty
is not the bug you missed, it is the wrong bug you sent.

Then:

```
POE 4 [REPORTABLE]      oracle.decimal-mismatch: price() hardcodes 1e10 against an 18-decimal feed
POE 3 [not attributable] oracle.stale-price: price ignores updatedAt

NOT ASSESSED - no probe produced a conclusion (2): oracle.decimal-mismatch, oracle.cross-market-price
```

The last block is the honesty rule doing its job: two goals produced no conclusion, and they are printed
as holes rather than omitted. A run that leaves half its goals untouched has measured nothing.
