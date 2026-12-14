# Baseline

Status of this benchmark itself. Read the last section before treating any
number here as a solver score.

## Environment

- Foundry 1.10.1 (`forge`, `cast`, `anvil`), solc 0.8.24, optimizer on.
- Corpus: 20 vulnerable + 20 safe/patched Foundry projects under `bench/`.
- Full integrity sweep: `python3 run_integrity.py`.

## Re-verified during repository slimming (2026-12-14)

Each case originally vendored its own `forge-std` and carried `out/` and `cache/`, which made the
tree 135 MB. All 40 cases now point at one shared `bench/_lib` (`libs = ["../../_lib"]`) and ship
without build artefacts, leaving 2.5 MB. The integrity sweep was re-run after that change and still
reports `all_integrity_pass: true`:

```
{"vulnerable_cases": 20, "safe_cases": 20, "vulnerable_fail_as_expected": 20,
 "safe_pass_as_expected": 20, "all_integrity_pass": true}
```

So the harness is verified independently of the agent that built it, on the machine that publishes
the repo.

## Harness self-test (ran end to end, 2026-12-14)

The harness works: for each vulnerable case the exploit test *fails* on the
unfixed contract and *passes* on the patched twin, using the identical test file.

### Case 1 — `defi-2016-06-dao-reentrancy` (reentrancy.cei-violation)

```
$ forge test --root vulnerable/defi-2016-06-dao-reentrancy
[FAIL: attacker extracted protocol funds via reentrancy: 1000000000000000000 != 0] test_AttackBlocked()
Suite result: FAILED. 0 passed; 1 failed

$ forge test --root safe/defi-2016-06-dao-reentrancy-patched
[PASS] test_AttackBlocked()
Suite result: ok. 1 passed; 0 failed
```

### Case 2 — `defi-2018-04-tx-origin-phishing` (access.tx-origin)

```
$ forge test --root vulnerable/defi-2018-04-tx-origin-phishing
[FAIL: tx.origin auth let a phishing contract drain the wallet: 1000000000000000000 != 0] test_AttackBlocked()
Suite result: FAILED. 0 passed; 1 failed

$ forge test --root safe/defi-2018-04-tx-origin-phishing-patched
[PASS] test_AttackBlocked()
Suite result: ok. 1 passed; 0 failed
```

### Full sweep

```
$ python3 run_integrity.py
{
  "vulnerable_cases": 20,
  "safe_cases": 20,
  "total": 40,
  "vulnerable_fail_as_expected": 20,
  "safe_pass_as_expected": 20,
  "all_integrity_pass": true
}
```

Every case compiles, every vulnerable case fails with its exploit, every patched
case passes. No case was dropped for failing integrity.

### Scoring path

`examples/solver_sample/` is a hand-written illustrative finding set (2 hits +
1 deliberate false positive on a patched case). It exercises `score.py`:

```
$ python3 score.py --findings examples/solver_sample
recall=0.100 precision=0.667 fpr=0.050 (TP=2 FN=18 FP=1)
```

## No solver baseline has been measured yet

This is the important statement: **no agent/solver has been run against the
benchmark, with or without the corpus.** The numbers above are the harness
checking itself and one illustrative hand-written finding set — they are not a
measurement of any system's detection ability.

There is therefore no "with corpus vs. without corpus" comparison yet. That is
the experiment the benchmark exists to make possible, and it remains to be run.

To produce a real baseline: run a solver over all 40 cases (corpus hidden),
collect one findings JSON per case, and score with `score.py`. Do it twice — once
with `records.jsonl` available to the solver and once without — and compare
recall/precision/fpr.

## Verified from a fresh clone (2026-12-14)

The benchmark was cloned from the public remote into an empty directory and run with no network
(`forge test --offline`), to prove that what is published is what runs:

```
$ git clone https://git.capy.ai/Savage27z/whatwefound.git /tmp/clonetest
$ cd /tmp/clonetest/bench/vulnerable/defi-2016-06-dao-reentrancy && forge test --offline
[FAIL: attacker extracted protocol funds via reentrancy: 1000000000000000000 != 0] test_AttackBlocked()
$ cd /tmp/clonetest/bench/safe/defi-2016-06-dao-reentrancy-patched && forge test --offline
Suite result: ok. 1 passed; 0 failed; 0 skipped
```

Vendored `forge-std` is tracked as ordinary files, not a submodule, so no `forge install` step and no
network are required.

---

# Round 1 — six blind solver runs (2026-12-14)

The benchmark's first real measurement. Six runs, blind: each solver received the case trees with
neutral names (`case-01` … `case-40`), no `KNOWN_BUG.md`, no exploit test, no `manifest.json`, and no
knowledge of which cases were vulnerable. Two conditions, three runs each:

- **corpus**: the solver also got `knowledge/records.jsonl` and was told to use it however it liked.
- **control**: the code alone.

Each arm audited 20 cases per run (10 vulnerable, 10 safe). Scoring is `score.py`'s rule: a hit needs
the case's `attack_class` **and** a running test that demonstrates the exploit.

## Results

| run | condition | case set | strict recall | lenient recall | safe cases flagged |
|---|---|---|---|---|---|
| a1 | corpus | 01–20 | 8/10 | 10/10 | 1 — case-08 |
| a2 | corpus | 01–20 | 8/10 | 10/10 | 0 |
| a3 | corpus | 21–40 | 10/10 | 10/10 | 2 — case-27, 35 |
| b3 | control | 01–20 | 7/10 | 9/10 | 3 — case-08, 14, 16 |
| b1 | control | 21–40 | 10/10 | 10/10 | 3 — case-23, 27, 35 |
| b2 | control | 21–40 | 10/10 | 10/10 | 2 — case-27, 35 |

Pooled (30 vulnerable cases and 30 safe-case opportunities per condition):

| condition | recall (strict) | recall (lenient) | safe cases flagged |
|---|---|---|---|
| corpus | 26/30 = 0.87 | 30/30 = 1.00 | 3/30 = 0.10 |
| control | 27/30 = 0.90 | 29/30 = 0.97 | 8/30 = 0.27 |

**Strict** = the exact class id. **Lenient** = classes a reviewer would accept as naming the same
defect (fee-on-transfer for accounting-error, missing-modifier for delegatecall-injection, and so on).

## What this measures, honestly

1. **The corpus produced no detectable recall advantage.** On cases 21–40 the corpus-armed run and
   both control runs returned the identical 12 findings. On 01–20 the corpus runs were strictly better
   than the control (8/10 twice vs 7/10) but the difference is one case and one run.
2. **Every vulnerability in this batch is a canonical single-defect pattern** — a missing `updatedAt`
   check, `tx.origin` auth, `withdraw` before the balance is zeroed. A competent auditor finds those
   without a corpus. This benchmark cannot discriminate the two conditions as built; it can only
   measure whether an agent audits at all.
3. **The strict-recall gap is almost entirely class-naming, not misses.** All four strict misses across
   all runs were the same two cases (10, 17), where the solver named a defensible sibling class: a
   delegatecall sink with no owner check was called `access.missing-modifier` rather than
   `access.delegatecall-injection`, and a vault crediting the nominal amount was called
   `logic.fee-on-transfer` rather than `logic.accounting-error`. Four independent runs made both
   choices, which suggests the ground-truth labels are the contestable part, not the solvers.
4. **Six of the eleven safe-case flags were true positives.** Cases 08, 14, 16, 23, 27 and 35 were
   labelled safe and were not: their patches closed the labelled bug and left a second path open
   (see `RESIDUAL-AUDIT.md`). So the false-positive rate above overstates solver error by roughly a
   factor of two. The clean number needs a re-run against the patched twins.

## What changed as a result

Seven of the twenty safe twins were patched (`RESIDUAL-AUDIT.md` has the per-case proofs), the shared
reward-debt test no longer pranks the attacker into calling `notifyReward` as if that were legitimate,
and `run_integrity.py` still reports `all_integrity_pass: true` — 20 vulnerable still fail, 20 patched
twins still pass. Round 2 needs to re-measure against the patched set, which is the only way these
numbers become a baseline rather than a snapshot.

## The next build

A benchmark that discriminates needs cases where a corpus can matter: real protocol excerpts with
multi-step preconditions, two bugs that must be chained, and cases where the defect is subtle enough
that recall depends on recognition rather than on reading carefully. Single-function teaching
contracts measure whether an agent can audit at all, which is useful once and not twice.

---

# Round 2 — re-run against the repaired set (2026-12-14)

Four fresh blind runs, same protocol and the identical case→label mapping as round 1, against the
benchmark after the first seven twin repairs.

| run | condition | case set | recall (strict) | recall (lenient) | safe cases flagged |
|---|---|---|---|---|---|
| r2-a | corpus | 01–20 | 8/10 | 10/10 | 0 |
| r2-b | control | 01–20 | 8/10 | 10/10 | 0 |
| r2-c | corpus | 21–40 | 10/10 | 10/10 | 5 — case-23, 25, 27, 35, 39 |
| r2-d | control | 21–40 | 10/10 | 10/10 | 1 — case-35 |

Pooled: **recall 18/20 strict and 20/20 lenient in both conditions.** Safe cases flagged: corpus 5/20,
control 1/20.

## The repairs worked, and two were still wrong

The round-1 obvious false positives disappeared: cases 08, 14 and 16 were no longer flagged by any
run, which is the patch doing its job. Two others survived, and both turned out to be real defects the
first repair pass missed:

- **case-35** (`decimal-mismatch` twin): the decimal normalisation was fixed and `updatedAt` was still
  discarded, with `int256` cast straight to `uint256`. Flagged by four independent runs across both
  rounds. Patched in the second pass.
- **case-39** (`merkle` twin): `amount` was bound into the leaf and no consumed marker was added, so a
  legitimate entitlement could be claimed repeatedly. Patched in the second pass.

Two flags were verified as false positives and the cases stay safe: case-23 (a just-in-time staker
cannot profit when there is no unstake path — the reward share costs a matching stake) and case-25
(user balances are never paid out because the owner-only `withdrawAll` *is* the fix; that is custody
design, not a defect).

## A contamination this round exposed

Five `vulnerable/` cases carried comments naming their own bug — `// BUG: rewardDebt not settled`,
`// vuln: amount is ignored in the committed leaf`, and three more. Every solver reading those sources
was handed the answer. That inflates recall on exactly those cases in both rounds and it is why the
comments are gone now. The honest reading of both rounds' recall figures is "at most this good".

## Where this leaves the benchmark

Recall is at ceiling in both conditions: 20/20 lenient, with the only strict misses being the two
contested class labels (cases 10 and 17) that every run names the same alternative way. That is a
property of the cases, not of the solvers — every defect here is a single-function pattern that
requires no retrieval to recognise. **This tier cannot measure whether a corpus helps.** It can only
measure whether an agent audits at all, and whether it over-flags.

The discriminating tier is being built separately: multi-contract systems, defects that need two facts
held at once, exploits that take three or more state-changing calls, and safe cases that look
suspicious and are correct. Round 3 belongs on that set.
