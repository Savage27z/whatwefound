# Detector artefacts: Slither, Echidna, Foundry

Three working suites plus a record set. Every red/green claim below is backed by raw tool
output committed in `*/runs/` and pasted into the per-tool READMEs. Nothing here was
"compiled in my head": the commands in this file are the commands that produced the logs.

## What is installed and what ran

| Tool | Version | Source | Evidence |
|---|---|---|---|
| Slither | 0.11.6 | `pip install slither-analyzer` (venv) | `slither/runs/*.log`, 17/17 pytest |
| solc | 0.8.24+commit.e11b9ed9 | `solc-select install 0.8.24` | used by all three tools |
| Echidna | 2.4.0 | GitHub release tarball `echidna-2.4.0-x86_64-linux.tar.gz` | `echidna/runs/*.log` |
| Foundry | forge 1.10.1 (7c15a1dd) | `foundryup` | `foundry-fuzz/runs/*.log`, forge-std v1.18.0 |

Results, produced on this machine on 2026-12-14. Echidna call counts to a counterexample move
with the seed, so the numbers in the per-suite logs are authoritative:

| Suite | Artefacts | Red | Green |
|---|---|---|---|
| Slither | 8 custom detectors | fires on 8 `Vulnerable.sol` | silent on 8 `Safe.sol` |
| Echidna | 6 property suites | 6 properties falsified | 6 properties hold for 20k-50k calls |
| Foundry | 6 stateful invariant suites | 6 invariants break | 6 invariants hold (256 runs x 64 depth) |

```
slither/runs/summary.txt      echidna/runs/summary.txt      foundry-fuzz/runs/summary.txt
```

## Layout

```
slither/            pip-installable plugin: 8 detectors, 16 example contracts, pytest, logs
echidna/           6 suites: targets/{Red,Green}.sol + echidna.yaml + run_all.sh + logs
foundry-fuzz/      forge project: src/*.sol pairs, test/*.t.sol invariants + handlers, logs
build_records.py   generator for /workspace/out/records.jsonl (23 records)
check_records.py   schema/enum/integrity self-check for the record set
make_readmes.py    regenerates the three per-tool READMEs from the logs
```

## Reproduce from scratch

```bash
python3 -m venv .venv && . .venv/bin/activate
pip install slither-analyzer solc-select pytest
solc-select install 0.8.24 && solc-select use 0.8.24

# 1) Slither detectors
pip install -e slither/
./slither/run_detectors.sh           # 16 runs -> slither/runs/
pytest slither/tests -q              # 17 passed

# 2) Echidna (binary release, no compiler build needed)
curl -sSL -o ech.tgz https://github.com/crytic/echidna/releases/download/v2.4.0/echidna-2.4.0-x86_64-linux.tar.gz
tar xzf ech.tgz && export PATH=$PWD:$PATH
./echidna/run_all.sh                 # 12 runs -> echidna/runs/

# 3) Foundry
curl -sSL https://foundry.paradigm.xyz | sh && foundryup
cd foundry-fuzz && forge build && ./run_properties.sh

# 4) Records
python3 build_records.py && python3 check_records.py
```

## Slither: the 8 detectors

Full statement of what each matches, its blind spots, and the raw CLI output is in
[`slither/README.md`](slither/README.md). Summary:

| Detector | Class | Red output |
|---|---|---|
| `dd-missing-access-control` | privileged setter with no caller check | 3 results |
| `dd-unchecked-transfer` | ERC20/low-level return ignored | 1 result |
| `dd-delegatecall-injection` | delegatecall target caller-controlled | 1 result |
| `dd-tx-origin-auth` | `tx.origin` gates a state change | 1 result |
| `dd-unprotected-initializer` | public `initialize*` with no guard | 1 result |
| `dd-missing-slippage` | swap with no min-out parameter | 1 result |
| `dd-unsafe-approve` | `approve(max)` unreset / caller-chosen spender | 1 result |
| `dd-reentrancy-no-cei` | state write after an external call | 1 result |

They are a real plugin, not scripts: `pyproject.toml` declares the
`slither_analyzer.plugin` entry point, so `slither --list-detectors` shows all eight and
`--detect dd-<name>` runs them through Slither's normal result/JSON pipeline.

Design notes that cost real debugging time and are therefore documented rather than hidden:

* Slither 0.11 splits `FunctionParameter` into `LocalVariable` and dropped
  `ExpressionStatement`; `state_writes()` resolves lvalues through `ReferenceVariable.points_to`
  instead of reading `.state_variable`, and "return value ignored" is computed from SlithIR
  use-def (`discarded_lvalues`) rather than from source shape.
* `HighLevelCall.function_name` is a `Constant`, not a `str` — comparing it directly to
  `"delegatecall"` silently matches nothing in some paths.
* Taint for the delegatecall detector starts from parameters, `msg.data`/`msg.sender`, and any
  storage slot an unauthenticated entry point can write; that last part is what lets it catch
  "stored implementation pointer" bugs without flagging owner-gated upgrades.

Corpus check (precision evidence): the pack was also run over 12 real OpenZeppelin Contracts v5
files at commit `333eff14b3ba` (`ERC20`, `ERC20Permit`, `ERC721`, `ERC4626`, `SafeERC20`,
`AccessControl`, `Ownable2Step`, `TimelockController`, `ERC1967Utils`, `UUPSUpgradeable`,
`ReentrancyGuard`, `ERC4626Fees`) — 8 detectors per file, **0 findings**. That says the
heuristics do not fire on well-audited code; it says nothing about recall, which is unmeasured
on third-party code.

## Echidna: the 6 property suites

Details and raw output: [`echidna/README.md`](echidna/README.md).

| Suite | Property | Red | Green |
|---|---|---|---|
| `erc4626-inflation` | attacker PnL <= 1 wei after deposit/donate/redeem | falsified (60 calls) | 50,040 calls |
| `lending-solvency` | debt <= collateral for every actor | falsified (80) | 20,000 |
| `amm-invariant` | reserveA*reserveB never decreases | falsified (100) | 20,000 |
| `reward-accounting` | sum(pending) <= pool balance | falsified (80) | 20,000 |
| `access-control` | only the deployer writes privileged slots | falsified (40) | 20,000 |
| `oracle-staleness` | `quote()` reverts when the feed is stale | falsified (5,880) | 20,000 |

Two things were required to make the fuzzer actually reach the interesting states, and both
are in the harnesses:

* every amount parameter is clamped with `%` inside the contract. Echidna's raw 256-bit values
  otherwise fail every `require` (`cash >= amount`, `staked >= amount`) and the campaign spends
  its budget on reverts — the first lending suite run produced "passing" for a bug that a
  four-call sequence triggers.
* time-dependent suites set `maxTimeDelay`/`maxBlockDelay` (and the reward suite depends on it)
  so `block.timestamp` actually moves; without it no rewards accrue and the stale-price check
  can never trip.
* the ERC-4626 property tolerates 1 wei of rounding dust. Two earlier versions were wrong in the
  other direction: first they compared share counts (they fail on the fixed vault for legitimate
  dust deposits), then they let attacker balances persist across calls (they failed on the fixed
  vault for a previous call's proceeds). Each target now resets its own state.

## Foundry: the 6 invariant suites

Details and raw output: [`foundry-fuzz/README.md`](foundry-fuzz/README.md). Each suite wires a
handler contract in with `targetContract(address(handler))` so the fuzzer only calls handler
functions, and asserts the property with `assertLe`/`assertTrue`/`assertFalse`:

| Suite | Invariant | Red | Green |
|---|---|---|---|
| ERC4626 | `invariant_attacker_no_profit` | FAIL (profit 2 > 1) | PASS |
| Lending | `invariant_debt_covered` | FAIL (`debt > collateral`) | PASS |
| AMM | `invariant_k_non_decreasing` | FAIL (k fell) | PASS |
| Rewards | `invariant_rewards_backed` | FAIL (owed 1e18+1 > 1e18) | PASS |
| Access | `invariant_only_deployer_writes` | FAIL | PASS |
| Oracle | `invariant_no_stale_quote` | FAIL | PASS |

`[invariant] runs = 256, depth = 64, fail_on_revert = false`. Handlers `bound()` inputs so the
sequence space is reachable, and use `vm.prank` to rotate actors (the deployer is a test
contract, not one of the fuzz actors).

## Records

`/workspace/out/records.jsonl` — 23 records, 15 incidents + 8 findings, validated by
`check_records.py` (schema keys, enum membership, id shape/uniqueness, minimum lengths, URL
shape, replay consistency). Every incident loss figure was read off the cited page during this
run (e.g. rekt.news "Mango Markets" states $115M; "Euler Finance" states $197M), and every
DeFiHackLabs `path` was confirmed to exist by listing the repository tree.

```
records: 23  kinds: {'incident': 15, 'finding': 8}
attack_class: oracle.spot-reserve-manipulation 4, reentrancy.cei-violation 3,
              access.missing-modifier 3, access.unprotected-init 2, others 1 each
chains: ethereum 20, solana 2, other 1, arbitrum 1, optimism 1, polygon 1, base 1
```

Deliberate limits, so the numbers are not over-read:

* `replay.block` is `null` everywhere and `replay.verified` is `unverified` for every
  incident. No public RPC was reachable from this machine (llamarpc returned HTTP 525,
  ankr requires a key, cloudflare-eth returned -32603), so no block number or transaction
  could be checked and none was guessed.
* Mango Markets, Wormhole, Warp Finance, The DAO and KyberSwap have no DeFiHackLabs
  reproduction — verified by walking the repo tree — so `replay.available` is false rather
  than pointing at a plausible-looking path.
* The 8 findings are `source: own-analysis, confidence: low`: they describe a pattern class
  demonstrated by the suites in this directory, not a historical loss. No loss amount is
  attached to them.

## What did not run, and why

1. **No mainnet-fork replay of any incident.** Foundry can do it (`forge test --fork-url`), but
   there is no working RPC endpoint from this sandbox, and I will not write a block number or a
   transaction hash I could not fetch.
2. **DeFiHackLabs reproductions were not executed.** The paths exist and are cited; running them
   needs the same fork URL. `replay.verified` says `unverified` for exactly that reason.
3. **No Solana/other-VM detectors.** The Slither pack is EVM-only; the two Solana incidents are
   recorded for the class they illustrate, not because a tool here can find them.
4. **Slither 0.10.x compatibility is untested.** The prompt asked for 0.10+, the installed
   release was 0.11.6, and the IR API used here (`.points_to` lvalue resolution, use-def over
   `ir.read`, `Constant` function names) is not stable across 0.10/0.11. If 0.10 is a hard
   requirement, expect to patch `util.py`.
5. **Recall is not measured.** Eight hand-written pairs prove a detector fires on the pattern it
   was written for; they say nothing about how many real instances of the class it misses. The
   OpenZeppelin run only bounds false positives.

## Which classes are NOT amenable to these tools

This is the part worth believing least optimistically. Pattern detectors earn their keep on
*syntactic* mistakes. Most money lost to smart contracts is not syntactic:

* **Lending/accounting maths** — interest index drift, reward-debt mismatches, share-price
  dilution, liquidation bonus arithmetic. Slither cannot see them; Echidna/Foundry can only
  find them if a human writes the exact invariant (solvency, monotonic k, rewards <= backing),
  and the invariant is where the intellect goes. A wrong invariant that passes is worse than
  no invariant.
* **Oracle design** — "spot reserves instead of TWAP", "one thin venue", "no staleness bound".
  A regex can spot `getReserves()` in a price path, but whether that is *the* bug depends on
  liquidity, decimals and the rest of the system. My `oracle.stale-price` finding is a
  checklist item, not a detector with acceptable precision.
* **Economic/governance attacks** — flash-loaned voting power, sandwich profitability, incentive
  misalignment, auction failure. Cross-transaction and off-chain; no static pattern exists.
* **Bridge message validation** — replay, spoofing, mint authorization, finality assumptions.
  Every bridge implements its own serialization; the bug lives in the protocol's semantics.
* **Cryptography** — ECDSA malleability, missing sig verification, merkle/zk verifier bugs.
  Needs a proof or a spec-diff, not a pattern.
* **Rounding/precision** — KyberSwap-class bugs need differential testing against a reference
  implementation or exhaustive small-value fuzzing of the exact formula; a "negatives" grep
  finds nothing useful.
* **Access-control semantics** — the detectors check that *a* guard exists. Whether the right
  address holds the role, whether a timelock is long enough, or whether the owner key is a
  single EOA is outside their reach (Ronin's keys were correctly guarded).
* **Cross-function and read-only reentrancy** — my CEI detector is order-only within one
  function; a reentrancy that hops functions, or that only corrupts a price read by a third
  party, is missed. Curve's Vyper miscompilation defeats every pattern detector by construction.
* **Compiler/VM-level bugs, upgrade storage collisions, and infra compromise** — Curve 2023,
  Parity 2017 (freeze), Ronin 2022. The record set keeps them because the taxonomy is about
  incidents; the artefacts here cannot find them.

Used honestly, the split is: Slither pack for triage of new code (fast, noisy on the classes it
covers, silent on the rest); Echidna/Foundry for the hand-written protocol invariants that
actually matter; a human for everything above.
