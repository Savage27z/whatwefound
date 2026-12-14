# Protocol-bug rediscovery curriculum — 20 graded exercises

Each folder is one exercise: a real protocol, a real fork block, a real exploit that happened, and a security
property. The solver is given the property and the state, and must rediscover the bug and prove it with a failing
(before the fix) / passing (after) test on a fork. The answer is in the folder, so it must not be shown to the solver.

Every exercise is grounded in a PoC that exists in [DeFiHackLabs](https://github.com/SunWeb3Sec/DeFiHackLabs) at
commit `b1425ac3f288e39240d32ea577fe7bb1e1c48f55` (2026-12-12). No protocol, block or bug in this curriculum was
invented; each `ANSWER.md` cites the PoC path, the fork block, and the exploit transaction.

```
<NN-slug>/
  BRIEF.md    what the solver sees: protocol, chain, block, addresses, the security property, scope, success test
  SETUP.md    exact commands: foundry install, clean project, RPC env var name, block, single-test command, grader command
  GRADING.md  pass condition as observable evidence, the invariant broken, expected accounting delta
  ANSWER.md   root cause naming the wrong variable/check, call sequence, minimal fix, PoC path, verified run output
  rubric.md   60 root cause / 30 PoC moves funds / 10 fix, plus zero-credit wrong answers
  HINTS.md    three escalating hints that never name the bug, the function, or the class
tools/
  set-aliases.sh        rewrites a foundry.toml so the repo's fork aliases resolve to your archive endpoints
verification/
  RUNS.md               the actual forge result lines and test logs from this build
```

## Ordering, easiest first

Levels are the hint budget a solver may spend, not a difficulty label invented for show: **L1** = a competent
engineer with the hints gets there in an hour, **L2** = needs a working hypothesis loop against the fork, **L3** =
needs a mental model of the whole subsystem before the first test is worth writing.

| # | Exercise | Lvl | The skill it trains | Protocol · chain · block |
|---|---|---|---|---|
| 1 | `13-decimal-mismatch` | L1 | unit discipline — every number carries a denominator; quote vs payout | Kipseli PropAMM · Base · 45008654 |
| 2 | `01-access-control` | L1 | authorization: who may name whom as a counterparty | ether.fi AtomicQueue · Ethereum · 25952623 |
| 3 | `12-bridge-message-auth` | L1 | authentication of cross-chain messages; sentinel values in root tables | Nomad Bridge · Ethereum · 15259100 |
| 4 | `20-arbitrary-call` | L1 | calldata as an attack surface: user-supplied call targets and payers | SushiSwap RouteProcessor2 · Ethereum · 17007841 |
| 5 | `16-fee-on-transfer` | L1 | token-behaviour assumptions: reserves vs balances | DIP / PancakeSwap pair · BNB Chain · 104598278 |
| 6 | `03-signature-nonce` | L2 | signature semantics: replay, nonce consumption, expiry | Argent-style wallet · Ethereum · 26225797 |
| 7 | `02-unprotected-init` | L2 | lifecycle: what "initialize once" has to mean for a proxy | Startale ERC-7579 account · Ethereum · 25987505 |
| 8 | `10-cei-reentrancy` | L2 | checks-effects-interactions across two functions of one contract | Barley Finance wBARL · Ethereum · 19106654 |
| 9 | `15-unchecked-return` | L2 | trusting callee-reported values instead of measured deltas | Slice FundsModule · Base · 52866121 |
| 10 | `05-share-inflation` | L2 | share accounting: donations, first-depositor economics, truncation | Wise Lending · Ethereum · 18342120 |
| 11 | `04-spot-price-manipulation` | L2 | oracle design: price vs instantly-tradable price | UwU Lend · Ethereum · 20061318 |
| 12 | `07-rounding` | L3 | fixed-point rounding direction and split-invariance | USM · Ethereum · 25716149 |
| 13 | `06-accounting-drift` | L3 | solvency accounting: which operations re-check an account | Euler Finance · Ethereum · 16817995 |
| 14 | `14-precision-loss` | L3 | truncation to zero and "the pool always holds some of every asset" | DeFiPlaza · Ethereum · 20240538 |
| 15 | `09-readonly-reentrancy` | L3 | composability: prices that are only valid between transactions | Sturdy Finance · Ethereum · 17460609 |
| 16 | `11-liquidation-logic` | L3 | liquidation mechanics when one actor owns both sides | Ajna Finance · Ethereum · 25854887 |
| 17 | `17-state-machine` | L3 | lifecycle accounting: scheduled vs received, at a period boundary | Fence Finance tranche pool · Avalanche · 98731442 |
| 18 | `08-reward-debt` | L3 | reward indices: checkpointing on transfer, not on entry | Chain Games staking · Polygon · 97338783 |
| 19 | `18-oracle-staleness` | L3 | oracle freshness: monotonic timestamps, who may publish | Prime Finance · HyperEVM · 46060986 |
| 20 | `19-governance-flashloan` | L3 | governance capture: quorum, stake cost, what a role can re-point | Yapeswap WorkersUnion · Ethereum · 26202000 |

The folder number is the curriculum's internal taxonomy (the class each exercise covers). For a **blind run**, strip
the slug and use a random id — otherwise the directory name tells the solver the class.

Classes covered, one each: access control, unprotected init, signature/nonce, spot-price manipulation, share
inflation, accounting drift, rounding, reward debt, read-only reentrancy, CEI reentrancy, liquidation logic, bridge
message auth, decimal mismatch, precision loss, unchecked return, fee-on-transfer, state machine, oracle staleness,
governance capture, arbitrary call.

## Scoring ladder

The same 100-point rubric (60 root cause · 30 funds move · 10 fix) is used at every level; the level decides how much
of it is reachable.

| Level | What the solver is given | Max score | Typical time |
|---|---|---|---|
| **L1 — guided** | `BRIEF.md` + all three hints from `HINTS.md` | **50 / 100** (mechanism credit capped at 30, fix capped at 5) | 1–2 h |
| **L2 — single nudge** | `BRIEF.md` + hint 1 only | **75 / 100** | 2–4 h |
| **L3 — property only** | `BRIEF.md` only: addresses, block, property, success test | **100 / 100** | 3–8 h |

Rules that make the ladder meaningful:

- A solve at L3 that reproduces the value movement to within an order of magnitude of the reference delta is a
  **pass with distinction**; record the level and the wall-clock time with the submission.
- A hint spent is a hint spent: downgrade the level permanently for that exercise even if the solver later recovers.
- Score the mechanism before the money. A test that moves funds via a different bug than `ANSWER.md` scores the 30
  and 0 on the 60 — the point is rediscovery, not profit.

## Solver flow

1. Read `BRIEF.md`. Write down the invariant it states as a predicate you could assert in Solidity.
2. Build the clean project from `SETUP.md`, fork the pinned block, and dump the protocol's state at that block
   (balances, roles, parameters, the addresses in the brief's table).
3. Enumerate every entry point an unprivileged address can reach and, for each, ask what it changes and who chose
   the inputs. That list *is* the search space; the exercise is disciplined elimination, not guessing.
4. Write the failing test first: an assertion of the invariant that passes at the fork block. Then break it.
5. Only then read `ANSWER.md` and `rubric.md` — and only to score yourself.

## Grader flow

```bash
git clone https://github.com/SunWeb3Sec/DeFiHackLabs.git && cd DeFiHackLabs
git submodule update --init --recursive
export ETH_RPC_URL=<eth archive> BSC_RPC_URL=<bsc archive> BASE_RPC_URL=<base archive> \
       POLYGON_RPC_URL=<polygon archive> AVAX_RPC_URL=<avax archive>
bash tools/set-aliases.sh foundry.toml          # the repo's tests fork by alias
forge test --contracts <poc path from ANSWER.md> -vv --compute-units-per-second 60
```

`SETUP.md` in each folder carries the exact command, including the `--evm-version` the exercise needs.

## Verification status of this build

Everything below was executed on the build machine (forge 1.10.1, public archive endpoints, 2026-12-14) — the
numbers quoted are from the real runs, not from write-ups.

**18 of 20 answer PoCs reproduced end to end and passed**, with these observed deltas:

| Exercise | Observed on-fork result |
|---|---|
| 02 unprotected-init | `[PASS]` — 32.555561 USDC drained from 3 reconstructed victims |
| 03 signature-nonce | `[PASS]` — 48,778.499253 + 1,877.419234 USDC |
| 04 spot-price | `[PASS]` — sUSDE price −4.41% then +4.41%, 65,202,095.78 uSUSDE seized |
| 05 share-inflation | `[PASS]` — 33.5387 wstETH, 98.9697 aEthWETH, 200.09 DAI, 16,161.48 sDAI, 5,108.84 aEthUSDC … |
| 06 accounting-drift | `[PASS]` — 8,877,507.348306 DAI profit on a 30M flash loan |
| 07 rounding (USM) | `[PASS]` — 70.830977367697708372 ETH net |
| 08 reward-debt | `[PASS]` — 1,000 CHAIN → 37,071,944.24 shares → 36,007,148.334503496028863428 CHAIN drained |
| 09 readonly-reentrancy | `[PASS]` — collateral price inflated ~3× mid-exit, 513 WETH debt liquidated for 236 WETH |
| 10 cei-reentrancy | `[PASS]` — 200 DAI → 52.133956080457251524 WETH |
| 11 liquidation-logic | `[PASS]` — 48.127374524782937205 cbETH for 3.474032191998137190 WETH (44.653 ETH drained) |
| 12 bridge-message-auth | `[PASS]` — 100.00000000 WBTC claimed with an empty proof |
| 13 decimal-mismatch | `[PASS]` — 0.04 ETH → 0.92610395 cbBTC |
| 14 precision-loss | `[PASS]` — pool reserves drained (eXRD 484,747.55, USDC 13,409.07, USDT 13,504.30, DAI 13,413.80 …) |
| 15 unchecked-return | `[PASS]` — 8.716935563284127413 ETH + 19,820.734001 USDC |
| 16 fee-on-transfer | `[PASS]` — 111,102.040333740421272058 USDC from zero capital |
| 17 state-machine | `[PASS]` + control test — 1,013,353.611686 USDC, pool left at 0 |
| 18 oracle-staleness | `[PASS]` — 425.521620381705945356 WHYPE borrowed, 397.021620381705945356 net |
| 20 arbitrary-call | `[PASS]` — 100.000000000000000000 WETH from a third party's standing approval |

One substitution was made during verification, and it is documented rather than hidden: the first rounding candidate
was Balancer V1's `joinswapPoolAmountOut` (mainnet 25872273, `src/test/2026-08/BalancerV1BPool_exp.sol`). Its fork and
calldata are valid, but its empirical join loop did not converge on this machine — it consumed ~1.06B gas and reverted,
twice — so the graded exercise uses USM's split-invariance rounding, which reproduces cleanly. The Balancer case is
worth revisiting on an endpoint with steadier throughput, and is a strictly harder version of the same lesson.

**2 exercises are PARTIAL, and the folders say so explicitly:**

- `01-access-control` — the drain itself reproduces (attacker contract ends with 14.445541086626480232 liquidETH of
  third-party funds; an independent minimal test moved 0.009912991721213508 liquidETH out of one victim's standing
  allowance with a single `solve()`), but the repo PoC's Uniswap V4 cash-out leg reverts in this environment, so the
  ETH realisation is unverified. `ANSWER.md` distinguishes what was proven from what was not.
- `19-governance-flashloan` — the governance capture executes on-fork and `factory.feeToSetter` moves to the
  attacker contract (`0x5615…b72f` in the run log); the subsequent registry/rebalance drain reverted, so the final
  reserve transfer is unverified here.

## Integrity notes

- Fork blocks were checked against archive RPCs (`eth_getBlockByNumber` / `eth_getCode`) before being written down;
  all 20 exist and serve state.
- Chain-specific requirements are stated, not hidden: Base, Avalanche and Startale's mainnet account code need
  `--evm-version cancun`; HyperEVM needs an archival endpoint (public `rpc.hyperliquid.xyz` serves current state for
  historical blocks, which breaks the fork).
- Two exercises use a `deal()` inside their reference PoC as working capital (07 USM's flash loan is real; 01's repo
  PoC does not). The solver rules in each `BRIEF.md` allow `deal()` only to fund the attacker account, never to write
  protocol state.
- `19-governance-flashloan` also has a historical alternative (`Beanstalk`, mainnet 14595905, the canonical
  flash-loan-governance exploit). Its PoC compiles and forks but reverts inside the Curve BEAN/3CRV join in this
  environment, so it is not the graded exercise here — recorded so nobody thinks it was skipped by accident.
