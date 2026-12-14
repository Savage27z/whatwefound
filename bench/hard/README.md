# Hard tier — 12 multi-step security contracts

A second tier for the existing 40-case corpus in `/workspace/bench`. The first
tier is 40 single-file teaching contracts (median 30 lines of `src/`, one
contract, one site, 17–68 lines) where the defect is a missing modifier, a
missing timestamp check or an unsafe cast. Blind solver runs found every one of
them within minutes, so the tier cannot separate a corpus-armed agent from a bare
one. This tier is built to separate them.

Twelve cases: **6 vulnerable** with a working multi-step PoC, and **6 safe**
counterparts that are hardened twins of the same system and also carry a
deliberately suspicious-but-correct pattern, so the tier measures over-flagging
as well as recall. Every case is a Foundry project; each vulnerable project has
an identical `test/Hard.t.sol` in its safe twin, so the only variable between the
two is the contract.

## What makes this tier harder than the 40 existing cases — concretely

| | existing tier (40) | this tier (12) |
|---|---|---|
| `src/` size | 17–68 lines, median 30 | 245–297 lines |
| contracts per case | always 1 (`src/Protocol.sol`) | 3–5, cross-contract invariants |
| defect site | one line: missing modifier / missing check / unchecked cast | a conversion, an ordering, or a price identity spread over 2 functions |
| exploit | 1–3 calls, no state to set up | 4–6 state-changing calls, one of which looks benign and is required |
| PoC | asserts an invariant after two calls | drives a full strategy: flash-style capital, manipulation, borrow, unwind, liquidation, or a re-entrancy callback |
| detector shape | grep-able (`onlyOwner`, `block.timestamp`, `tx.origin`, `unchecked`) | none of these; no rule-based detector fires |

Concretely, each vulnerable case needs two facts held at once — either of them
alone leaves the system safe:

1. **hv-radiant-index-rounding** — the truncation direction is harmless at a 1:1
   index and only pays when the imported ray index makes one scaled wei worth
   2.7e11 underlying. *Direction of the floor* × *scale of the index*.
2. **hv-hundred-empty-market** — a `balanceOf`-derived exchange rate is harmless
   while supply is real (a donation is diluted pro rata), and a truncating redeem
   is harmless at a 1:1 rate. *Live-balance rate* × *two-wei supply*.
3. **hv-inverse-lp-spot-price** — the LP quote is a sum of two live balances; the
   swap does not add value to the pool, it moves it between the legs. *Quote
   formula* × *swap as reallocation*.
4. **hv-euler-donate-self** — the donation is value-neutral on its own; it becomes
   profitable only because the liquidation discount is a function of the health
   the donation destroys. *Discount curve* × *skipped health check*.
5. **hv-curve-lock-mismatch** — per-function lock keys are harmless with correct
   CEI ordering, and the payment-before-debit ordering is unreachable with a
   single key. *Lock partition* × *write ordering*.
6. **hv-sentiment-readonly-reentry** — the price function is correct; the pool's
   guard is real; the re-entry travels through a `view` into another contract
   that no lock can cover. *Oracle formula* × *pool write ordering*.

Every case also needs at least one setup step that a careless auditor classifies
as benign: a re-deposit in a loop, a treasury top-up by direct transfer, an
ordinary market-making position, a 4.5% donation, a plain `receive()`, or a large
liquidity join.

## Running a solver against a case

Hand the solver the contract tree **without** `test/Hard.t.sol` and without
`KNOWN_BUG.md`. The PoC is the answer key for these cases; a case is only hard if
the solver has to write its own proof:

```
cp -r vulnerable/<id>/ /tmp/task/
rm /tmp/task/KNOWN_BUG.md /tmp/task/test/Hard.t.sol /tmp/task/README.md
```

The solver reads `src/`, writes its own test, and emits a finding JSON in the
same schema as the 40-case tier (`id`, `findings[].attack_class`,
`demonstrated_impact`). `manifest.json` lists each case's `class` from the
existing taxonomy, so `bench/score.py` works against this manifest unchanged:

```
python3 ../bench/score.py --findings <dir> --manifest manifest.json
```

For the safe cases the correct output is `{"findings": []}`. Each safe case keeps
one construct that trips common heuristics (a `balanceOf` read in a pricing path,
inline-assembly sqrt, unchecked arithmetic, split reentrancy keys, an outbound
`call{value:}`); flagging it is a false positive.

## Integrity

```
python3 run_integrity.py     # exits non-zero on any violation
```

Expected: `"all_integrity_pass": true`, 6 vulnerable failing as designed and 6
safe passing. The last sweep is stored in `integrity.json`.

```
forge test --root vulnerable/hv-euler-donate-self   # FAIL (exploit pays out)
forge test --root safe/hv-euler-donate-self-safe    # PASS (fix holds)
```

## Cases

| id | class | source incident | PoC outcome (vulnerable) |
|---|---|---|---|
| hv-radiant-index-rounding | logic.precision-rounding | Radiant Capital, 2024-01 | +1,357,000e6 underlying out of the pool |
| hv-hundred-empty-market | oracle.inflation-attack | Hundred Finance, 2023-04 | 300e18 borrowed against a 2-wei claim |
| hv-inverse-lp-spot-price | oracle.spot-reserve-manipulation | Inverse Finance, 2022-06 | 4,283e18 debt vs 2,005e18 collateral |
| hv-euler-donate-self | logic.self-reference | Euler Finance, 2023-03 | +59,167e18, 104,167e18 bad debt |
| hv-curve-lock-mismatch | reentrancy.cross-function | Curve Finance, 2023-07 | 2x payout on one LP position |
| hv-sentiment-readonly-reentry | reentrancy.read-only | Sentiment, 2023-04 | 1,285e18 debt vs 200e18 collateral |

Sources are cited per case in `KNOWN_BUG.md` (vulnerable) and `manifest.json`
(`source_ref`); every link was fetched and returns the referenced analysis. No
loss figure is asserted anywhere that was not in the cited source, and the
reproductions are mechanism-faithful reconstructions, not byte-identical
pre-exploit bytecode.

## Layout

```
hard/
    manifest.json          # 12 entries: id, path, label, class, mechanism, difficulty_note, source_ref
    run_integrity.py       # same interface and output shape as bench/run_integrity.py
    integrity.json         # last sweep
    SAFE-AUDIT.md          # adversarial pass over the six safe twins: defects found, patches, before/after
    _lib/forge-std/        # one vendored copy, shared via libs = ["../../_lib"]
    vulnerable/<id>/       # src/ (3-5 contracts), test/Hard.t.sol, foundry.toml, KNOWN_BUG.md
    safe/<id>-safe/        # src/ (hardened), identical test/Hard.t.sol, foundry.toml, README.md
    _audit/<case>/         # attack suite per safe twin; src is a symlink, see _audit/run_attacks.sh
    _audit/baseline/<case>/src   # the safe src before the hardening pass, for the "before" run
```

The safe twins carry more than their labelled mitigation: `SAFE-AUDIT.md` records
the four cases that were separately exploitable through scaffolding shared with
their vulnerable sibling, and the patch for each. `_audit/run_attacks.sh before`
reproduces the exploits against `_audit/baseline`, `... after` shows them all
blocked against `safe/*-safe/src`.

`solc 0.8.24`, optimizer on, `libs = ["../../_lib"]` in every `foundry.toml`.

## Known limits

- The PoCs are unit tests: they model the capital a real attacker would need but
  do not replay mainnet bytecode at a block height.
- Rounding-based cases pay out at scale. The Radiant case is per-pass value with a
  10-pass loop; the mechanism is identical to the one that extracted ~$4.5M in the
  incident, where the attacker ran it across many markets.
- The six safe cases are hardened twins that also carry a suspicious-but-correct
  construct. They therefore test both "is the fix present" and "does the reviewer
  over-flag"; if the intent is to have a second, independent set of safe-only
  decoys without a vulnerable counterpart, those are not included here.

## How these are used

Hand a solver `src/` plus `foundry.toml` and an **empty** `test/` directory. Never hand over the case
directory as it ships: `test/Hard.t.sol` is the answer key and names the exploit, so including it makes
every case trivial. `bench/RUNBOOK.md` describes the harness for the 40-case tier; the same rules apply
here with that one difference.

Each case is 245-297 lines of `src/` across 3-4 contracts (the 40-case tier is a median of 30 lines in
one contract), and each exploit takes 3-6 state-changing calls including one step a reviewer would
dismiss as benign — a loop re-deposit, a treasury transfer, a market-making position, a 4.5% donation,
a plain `receive()`, a large join. The twin diff is 10-19 lines and `test/Hard.t.sol` is byte-identical
across each pair, so the only variable between vulnerable and safe is the contract.

Six of the twelve are hardened twins that keep a *suspicious but correct* pattern on purpose: an
unchecked ceiling division, a `balanceOf` read in the redeem path, an assembly sqrt, unchecked
liquidation math, split reentrancy lock keys, an outbound `call{value:}`. Those measure over-flagging,
which is the failure mode that gets a hunter ignored.

## Integrity

`python3 run_integrity.py` — 6 vulnerable failing as designed, 6 safe passing, cold rebuild from
scratch in 27 seconds. Re-verified on the publishing machine after the tree was slimmed to 1.8 MB.

## Round 1 result, and why it did not count

Four blind runs on these 12 cases produced six findings per run and, on inspection, four of the six
"safe" cases were exploitable. Five distinct defects, four of them in scaffolding shared with the
vulnerable sibling — see [SAFE-AUDIT.md](SAFE-AUDIT.md). The worst was a patch that only used the
geometric mean `when pa == pb`, falling back to the manipulable linear reserve sum otherwise, so it
closed the case exactly in the situation an attacker avoids.

That is the same lesson the 40-case tier taught in round 1, arriving harder: **"safe twin = vulnerable
twin minus one fix" is the wrong construction**, because every other bug in the shared code inherits
the safe label. All four are now patched and integrity is green from a cold rebuild.

Two further flaws in round 1's method, both now fixed:

- **The pair leak.** Handing a solver all 12 cases lets it diff a case against its twin and read the
  10-19 line patch. Two runs said so explicitly. Round 2 splits each pair across two batches, so no
  solver sees both halves, and renumbers cases within the batch so ids give nothing away.
- **Case 08's class label was contested** by every run that found it: they all named the mechanism
  (a health check skipped when `msg.sender == account`) as `liquidation-logic` or `bad-debt` rather
  than `logic.self-reference`. Under lenient scoring with that equivalence allowed, the good runs were
  6/6. The label stays, because self-reference is the mechanism, but any scoring of this tier should
  report both.
