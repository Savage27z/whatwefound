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
