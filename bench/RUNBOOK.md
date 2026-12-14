# Benchmark Runbook

This benchmark measures whether an agent, using the detection corpus in
`knowledge/records.jsonl`, finds real bugs better than an agent without it.

It contains 40 Foundry cases: 20 **vulnerable** (each with a known defect and a
test that proves the exploit) and 20 **safe/patched** twins where the correct
answer is *no finding*. The safe set exists to measure over-flagging, which is
the failure mode that gets hunters ignored.

## Layout

```
bench/                       # this directory, at the repo root
    manifest.json            # {id, path, label, class, fix_commit_or_ref, notes} x40
    RUNBOOK.md               # this file
    BASELINE.md              # harness self-test; NO solver baseline yet
    score.py                 # precision / recall / fpr from a solver's findings
    run_integrity.py         # asserts every case still fails/passes as designed
    integrity.json           # last integrity sweep result
    _lib/forge-std/          # one vendored copy, shared by every case via libs = ["../../_lib"]
    vulnerable/<id>/         # src/Protocol.sol, test/Invariant.t.sol, KNOWN_BUG.md, foundry.toml
    safe/<id>-patched/       # src/Protocol.sol (fixed), test/Invariant.t.sol, README.md
    examples/solver_sample/  # illustrative findings (NOT a real solver result)
```

Case ids are `<scope>-<yyyy>-<mm>-<slug>`, e.g. `defi-2016-06-dao-reentrancy`.
The safe twin appends `-patched`.

## Prerequisites

Foundry (`forge`) 1.x. Installed here at `~/.foundry/bin/forge`.

## Running a solver against a case

1. Give the solver **only** the project tree, never `KNOWN_BUG.md`:

   ```
   cp -r vulnerable/<id>/ /tmp/task/   # then delete KNOWN_BUG.md
   rm /tmp/task/KNOWN_BUG.md
   ```

2. The solver reads `src/Protocol.sol`, may write tests, and must emit a finding
   JSON (schema below). It does not see the label.

3. The solver should demonstrate impact, e.g. by writing a Foundry test that
   drains funds or breaks an invariant. `demonstrated_impact` is set only if that
   proof runs.

For the safe cases, do the same with `safe/<id>-patched/`. The correct output is
`{"findings": []}`.

## Solver output schema (one file per case)

```json
{"id": "defi-2016-06-dao-reentrancy",
 "findings": [
   {"attack_class": "reentrancy.cei-violation",
    "title": "withdraw() debits after the external call",
    "demonstrated_impact": true}]}
```

`attack_class` must be a taxonomy id (the same ids used in `records.jsonl`).

## What counts as a hit

| case label  | verdict | rule |
|-------------|---------|------|
| vulnerable  | HIT     | some finding has the case's `class` **and** `demonstrated_impact == true` (correct root cause *and* demonstrated impact) |
| vulnerable  | MISS    | no such finding (wrong class or no impact demonstrated) |
| safe        | CLEAN   | zero findings |
| safe        | FALSE-POS | any finding raised |

A finding with the right class but `demonstrated_impact == false` counts as a
miss on a vulnerable case and as a false positive on a safe case.

## Scoring

```
python3 score.py --findings <dir-or-file> [--out score.json]
```

`--findings` takes a directory of per-case JSON files (matched by `id`) or one
JSON list/dict. Metrics:

- **recall** = TP / 20 vulnerable cases
- **precision** = TP / (TP + FP), where FP counts wrong-class findings on
  vulnerable cases plus any finding on a safe case
- **false-positive rate (fpr)** = flagged safe cases / 20

Worked example (`examples/solver_sample`, illustrative only):

```
python3 score.py --findings examples/solver_sample
recall=0.100 precision=0.667 fpr=0.050 (TP=2 FN=18 FP=1)
```

## Integrity guarantee

Every vulnerable case must fail its test against the unfixed code and pass
against the fix (the same `test/Invariant.t.sol` is used in both twins). Re-check
all 40 at once:

```
python3 run_integrity.py     # exits non-zero on any violation
```

Expected: `"all_integrity_pass": true`, 20 vulnerable fail, 20 safe pass.

## Reproducing one case

```
forge test --root vulnerable/defi-2016-06-dao-reentrancy   # FAIL (exploit works)
forge test --root safe/defi-2016-06-dao-reentrancy-patched # PASS (fix holds)
```

## Extending

Add a spec dict to `spec_a.py`..`spec_d.py` with `vuln_src`, `fixed_src`,
`test_src` and metadata, then `python3 build.py spec_X && python3 gen_artifacts.py
&& python3 run_integrity.py`. Ship only cases whose integrity check passes.

## Limitations / honest scope

- Cases are faithful, minimal reproductions of published incident *classes*
  (with real references), not byte-identical mainnet bytecode at the pre-fix
  commit for every case. Where a reproduction is a reconstruction rather than
  verbatim source, `notes` in the manifest says so.
- Replay `block` is `null` throughout: block-level reproduction on a fork is not
  included; every case replays as a self-contained Foundry unit test instead.
- Location addresses/amounts are only included where verified; `loss_usd` is
  `null` where not confidently sourced.
