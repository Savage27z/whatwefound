# How an agent uses this corpus

This file is the operating procedure for an AI auditor (or a human running one) pointed at a live protocol. It assumes `data/records.jsonl`, `patterns/`, `manual/` and `poc/` are populated.

## 0. Frame the target (5 minutes, before any reading)

Write down, in this order:

1. **Assets** — every token, share, LP position and NFT the protocol holds or can move. If you cannot name what leaves, you cannot claim impact.
2. **Entry points** — every external function reachable by an unprivileged address, then every one reachable with a role.
3. **Trust boundaries** — each place value or authority crosses a boundary: user→contract, contract→oracle, contract→bridge, contract→agent/keeper, chain→chain.
4. **Invariants** — the assertions that must hold after *any* call sequence (see the invariant catalogue in `manual/<protocol-type>.md`).

Everything after this is hypothesis testing against those four lists.

## 1. Load the right prior knowledge

```bash
python3 tools/corpus.py brief <class> [<class> ...]          # study brief for the classes you suspect
python3 tools/corpus.py find --protocol lending --min-loss 1000000
python3 tools/corpus.py find --class oracle.spot-reserve-manipulation
```

Read `manual/<protocol-type>.md` for the 12 questions that historically find criticals in that protocol shape, and `manual/attack-trees.md` for the class you are chasing. Do not read the corpus end-to-end; read the slice that matches the target.

## 2. Turn each invariant into an attack hypothesis

For every invariant, ask the record-shaped questions:

- Which **precondition** in the records could hold here (capital, role, timing, token behaviour)?
- Which **code signal** from `detection.code_signals` appears in this codebase?
- Which **call sequence** from `attack_steps` is possible given the entry points?
- What would the **PoC** look like, and can I write it in this repo's test harness?

A hypothesis you cannot express as a failing test is not yet a finding.

## 3. Prove it

Write the attack as a test, not as a paragraph. Use `poc/replay.sh` conventions and `detectors/invariants/` skeletons: fork at the deployed state, fund the attacker, execute the sequence, assert on the delta in the protocol's own accounting and in the attacker's balance.

Rules that keep proofs honest:

- Assert **money moved**, not that a function returned success.
- Test the exact deployed configuration; do not "fix" setup until the attack works.
- Try the same sequence twice in one test (idempotency), and from a second actor (permission).
- If the exploit only works with a privileged caller, it is a different (usually lesser) bug — label it.

## 4. Grade it before you report it

Run the triage ladder in `manual/triage.md`:

1. Is the impact in scope for the program (fund loss vs freeze vs griefing vs admin-only)?
2. Is it reachable by an unprivileged actor, or does it need a role the program excludes?
3. Is it a duplicate of a known issue (check the program's known-issues list first)?
4. Is the loss bounded (percent-of-funds caps, TVL at risk)?
5. Does the PoC survive a reviewer running it cold?

## 5. Write the report from the record shape

The corpus record structure is also the report structure:

```
Title: <impact> via <root cause> in <function>
1. Root cause        <- root_cause, one paragraph, name the variable/check
2. Preconditions     <- bullet list, each verifiable by the reviewer
3. Attack path       <- numbered steps / code path, exactly as in the PoC
4. Proof of concept  <- test, exact command, expected output
5. Impact            <- quantified in assets, and in the program's own severity language
6. Fix               <- minimal diff, not a lecture
```

## 6. Feed the corpus

When you finish a hunt, add what you learned: a new record for a novel class instance, a `detection.grep` line that would have caught it, or a false-positive note in the matching pattern pack. The corpus is only as good as the last reviewer who wrote down why a hunch died.
