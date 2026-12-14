# What actually failed, and what it means for trust

Every number here is a count of rows produced by `replay.sh` on this machine on 2026-12-14,
recorded in `~/capy/work/raw2.jsonl`, `raw-results.jsonl`, `redo.jsonl`, `redo2.jsonl`,
`raw3.jsonl`, `raw4.jsonl`. Denominator = **62 unique PoCs** (a stratified sample of the 815
`*_exp.sol` files that contain `testExploit`, weighted toward BSC and Ethereum with a spread
across 2017-2026).

## Headline

| outcome | count | share |
|---|---|---|
| **pass** — compiled and ran green on a real fork | **48** | 77.4 % |
| `test_failed` — compiled, ran, assertion/revert failure | 8 | 12.9 % |
| `compile_error` — the target file itself will not compile | 3 | 4.8 % |
| `error` — no usable RPC left after retries | 1 | 1.6 % |
| `no_tests` — forge finds no matching test in the file | 1 | 1.6 % |
| `harness_error` — I killed a run that stalled on a slow RPC | 1 | 1.6 % |

Verified passes by chain: bsc 18, ethereum 14, arbitrum 6, base 4, polygon 2, avalanche 2,
optimism 1, linea 1.

Wall-clock per passing replay: min 1 s, median 6 s, max 105 s, total 737 s for 48 runs
(mean 15.4 s). The long tail is the RPC, never the EVM.

## Failure class 1 — RPC exhaustion (1 case, plus every stall)

`Optimism_exp` burned 148 s across both optimism endpoints
(`mainnet.optimism.io`, `optimism.drpc.org`) and ended with `error`; both returned rate-limit
responses and no retry budget could recover it. Several other tests stalled for 5–10 minutes in
the same pattern before I killed them and re-ran later — those are the cases that eventually
passed on a second attempt (`MONA_LisaVault`, `LFI_exp`, `Platypus02`, `DeltaPrime`).

**Trust implication:** an `error` here is an infrastructure statement, not a statement about the
PoC. Those four PoCs were re-run and passed. `Optimism_exp` remains untested, not disproven.

## Failure class 2 — uncompilable legacy test (3 cases)

These fail inside the target file, so no amount of `--skip`-ing siblings helps:

| file | solc error | cause |
|---|---|---|
| `src/test/2025-11/Moonwell_exp.sol` | Stack too deep | too many locals in `testExploit`; needs `via_ir` |
| `src/test/2026-03/AlkemiEarn_exp.sol` | Identifier already declared | re-declares `address attacker` which `src/test/basetest.sol:27` already declares |
| `src/test/2026-05/INKFinance_exp.sol` | (resolved at compile, fails at runtime) | compiled after skipping `VerusBridge_exp.sol`, then `test_failed` |

A fourth class of the same family lives in *sibling* files and **is** recoverable: `forge test
--match-path X` compiles all of `src/`, so `VerusBridge_exp.sol` (stack too deep),
`SaturnProtocol_exp.sol` (an em-dash inside a `console.log` string), `StableMath.sol` (missing
`@balancer-labs` dependency), `TSURU_exp.sol` and `CloberDEX_exp.sol` (undeclared / duplicate
identifiers) each blocked *unrelated* PoCs until the harness learned to append them to `--skip`.
That fix converted `TrustedVolumes`, `RICE`, `Pledge`, `YYS`, `EXcommunity` and `DeltaPrime`
from `compile_error` to `pass` — 6 of the 48.

**Trust implication:** before this harness, roughly 10 % of "replay failures" were compiler
noise from files nobody was trying to run.

## Failure class 3 — the PoC itself does not reproduce (8 cases)

Compiled and executed; the exploit assertion or an inner call reverted at the pinned block.

| file | chain | block | note |
|---|---|---|---|
| `2021-06/SafeDollar_exp.sol` | polygon | 16,225,172 | reverted |
| `2021-12/Grim_exp.sol` | fantom | 25,345,002 | reverted; fantom archive is `1rpc.io/ftm` only |
| `2022-04/Beanstalk_exp.sol` | ethereum | 14,595,905 | governance-attack PoC needs a multi-tx sequence the single test does not model |
| `2023-08/Leetswap_exp.sol` | base | 2,031,746 | corpus was manipulated after the fact; block too early for the state the PoC assumes |
| `2024-04/ATM_exp.sol` | bsc | 37,483,300 | reverted |
| `2025-07/Unverified670471_exp.sol` | ethereum | 23,006,171 | `EvmError: Revert` |
| `2026-06/DLMC_exp.sol` | bsc | 106,091,606 | reverted |
| `2026-08/BalancerV1BPool_exp.sol` | ethereum | — | reverted |

**Trust implication:** these are *honest negatives*. Do not put them in a knowledge base as if
they were reproducible, and do not "fix" them by editing the PoC — a PoC that only passes after
you weaken its assertion teaches nothing.

## Failure class 4 — harness/selection artifacts (2 cases)

* `2024-03/SSS_exp.sol` (`no_tests`): the contract is `SSSExploit is BaseTestWithBalanceLog` and
  its own header documents `--match-contract SSSExploit`. Under `--match-path` plus a narrowed
  `FOUNDRY_SRC`, forge reports no tests. Not a PoC problem; a filter problem.
* `2022-03/Agave_exp.sol` (`harness_error`): gnosis RPC (`rpc.gnosischain.com`) is slow enough
  that the run exceeded my patience budget and I killed it. Untested, not disproven.

## Caveat class — passes that cheat the precondition

7 of the 48 passes only work because the test fabricates a precondition. Each is marked in
`replay/verified.jsonl` `notes` with `CAVEAT: <what was cheated>`, detected by walking the
`testExploit` body for `vm.prank` of a privileged/third-party address and for `deal(...)` with a
non-zero amount:

| PoC | cheat |
|---|---|
| `BadGuysbyRPF_exp` | `cheats.prank(owner)` flips `pauseMinting` before minting 400 |
| `RES_exp` | `vm.prank(0x3F69…)` impersonates a DODO flash-loan provider |
| `LaunchZone_exp` | `deal(BUSD, this, 50e18)` hands the attacker the swap capital |
| `LFI_exp` | `deal(LFI, this, 86_000e18)` fabricates the staking principal |
| `TheStandard_io_exp` | `deal(PAXG, this, 100e9)` fabricates the collateral |
| `BankrollStackPlus_exp` | `vm.prank(UNISWAP_V4_POOL_MANAGER)` stands in for a V4 `take()` flash loan |
| `TrustedVolumes_exp` | `deal(USDC, this, 4)` — 4 wei of order dust, cosmetic |

**These are valid replays and invalid exercises.** The fork state is real, the exploit logic is
real, but the precondition was handed to the attacker by the cheat code. Anyone building training
tasks from `verified.jsonl` must filter on that note.

Conversely `MONA_LisaVault_exp` is *not* flagged: its header describes an insider LP pull, but the
implementation pranks only `address(this)` and reproduces stage 2 alone — the comment overstates
what the code does, and the detector follows the code.

## Coverage I could not reach

* **Chains with no keyless archive**: none remain undiscovered for bsc/ethereum/arbitrum/polygon/
  optimism/base/avalanche/gnosis/fantom/linea — linea turned out to work through
  `linea.drpc.org`, discovered only because `Velocore_exp` passed. `blast`, `mantle`, `zksync`,
  `celo`, `moonriver`, `cronos`, `sei`, `citrea` have no keyless archive and were not replayed.
* **815 exploitable PoCs, 62 sampled.** The 77 % pass rate is from this sample; the corpus
  contains far more 2026-era files that lean on `balanceLog`/`basetest` helpers and are more
  likely to be the ones that do not compile.
* **Multi-transaction attacks** (e.g. Beanstalk's governance proposal executed in an earlier
  block) cannot pass as a single `testExploit()` and are systematically under-counted here.
