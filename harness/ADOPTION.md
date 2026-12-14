# ADOPTION.md — grafting a handler onto a real protocol in under an hour

Four harnesses in this repo, one per protocol shape. This file is the transfer
procedure: what to point at, what to bind, which ghost variables to add, and the traps
that make adopted handlers silently useless.

Read the per-project README first; it names every invariant and what it does **not**
cover. This document is the 60-minute path.

---

## 0. The mental model

An invariant harness is three things:

1. **Target** — the deployed system. Only the handler is fuzzed:
   `targetContract(address(handler))`.
2. **Bindings** — handler functions that call the target with fuzzed arguments, clamped
   so they *usually succeed*.
3. **Ghosts + invariants** — state the harness records independently (sums, high-water
   marks, per-user accumulators) and properties that must hold after *every* call.

The failure mode of nearly every adopted-in-a-hurry harness is #2: the handler reverts
on 95 % of calls, the fuzzer spends its 16 384 calls bouncing off `require`s, and the
green result means nothing. Section 4 is dedicated to that.

---

## 1. Minute 0–10: pick the invariants before writing code

Pick the 3–6 properties whose violation would be a paid finding. For each, write one
line about *what state it reads*. If an invariant reads nothing the handler changes, it
is decoration.

| Shape | The invariant that usually pays | Reads |
| --- | --- | --- |
| Lending | `Σ debt ≤ Σ collateral × threshold`; `totalBorrows == Σ userDebt`; `balanceOf(pool) ≥ claimed accounting` | pool debt/collateral/cash accounting |
| Vault 4626 | `pps` monotone except declared loss; `convertToAssets(totalSupply) == totalAssets`; `Σ claims ≤ assets` | vault share price and balances |
| AMM | `k/L²` non-decreasing; `reserves == balances`; fee actually charged | reserves, LP supply, balances |
| Staking | `Σ claimable ≤ funded`; per-user `earned + claimed` == reference integral | reward bookkeeping |

Then write the **deliberate bug** you expect the harness to catch, before you write the
handler. If you cannot name a single-line mutation that should turn the suite red, the
invariant is not testable yet. Every harness in this repo ships with that demonstration
recorded in its README.

---

## 2. Minute 10–30: bind the entrypoints

One handler function per entrypoint. Bind only what you want fuzzed; leave views alone.

**Choosing the target.** Fork mainnet at a block (`vm.createSelectFork`) when token
addresses, decimals, oracles and hooks matter — they almost always do. Otherwise deploy
the contracts fresh with mock dependencies, as this repo does (faster, more calls/second).

**Clamping, the only part that matters.** Never `bound(amount, 0, type(uint96).max)`.
Ask the protocol what is possible:

```solidity
// lending (this repo)
uint256 maxB = pool.maxBorrow(actor);
amount = bound(amount, 0, maxB);          // always succeeds, exercises the real edge
// aave/compound equivalents: getUserAccountData / getAccountLiquidity → headroom
// vault 4626
shares = bound(shares, 1, vault.maxRedeem(actor));
// amm
amountIn = bound(amountIn, 1, tokenIn.balanceOf(actor));
// staking
amount = bound(amount, 1, stakeToken.balanceOf(actor));
```

**Bind the adversary too.** A handler that only plays fair tests nothing at the boundary.
This repo ships deliberate probes:

- `withdrawBeyondAllowance` → asks for `maxWithdraw + extra` and counts a violation if it
  *succeeds*. Inverted-bound probes are the cheapest way to prove a check exists.
- `borrowBeyondLimit`, `swap` with an inflated `minOut`, `flashStake` on a clean account.

**`try/catch` every binding.** With `fail_on_revert = false` a revert is a wasted call;
catch it, bump `rejectedCalls`, keep going. Then assert `rejectedCalls` is *not* the bulk
of `depositCalls + rejectedCalls`; if it is, your bounds are wrong (see §4).

**Deterministic seed in `setUp`.** Call every binding once, with arguments you know
succeed, before the fuzzer starts. Then `assertGt(bindingCalls, 0)` in a dedicated
`invariant_handlerExercisedEveryPath`. Reachability of liquidation is the hard one: fund
a liquidator on day zero, crash the price, and assert `liquidationCalls > 0`.

**foundry.toml** — the settings that make runs comparable:

```toml
[invariant]
runs = 256
depth = 64
fail_on_revert = false     # count reverts as no-ops, do not stop the run
shrink_run_limit = 500
```

`runs × depth` = 16 384 calls. That is enough to find ordering bugs in a 4-actor handler.
A ten-minute campaign is 2 048 runs.

---

## 3. Minute 30–45: add ghosts

A ghost is state the harness owns, updated by the handler, that the invariant trusts
more than the contract's own getters. Pattern:

```solidity
(uint256 dPre, uint256 cPre) = (pool.userDebt(a), pool.userCollateral(a));  // snapshot
try pool.borrow(amount) { borrowCalls++; } catch { rejectedCalls++; }
_sync(a, dPre, cPre);                                                      // delta
```

Per shape, the ghosts that carry weight:

| Shape | Ghost | Why |
| --- | --- | --- |
| Lending | `ghostSumDebt`, `ghostSumCollateral`, `ghostBadDebtSeen`, `overAllowanceWithdraws`, `overLimitBorrows` | Independent Σ vs the protocol's accumulator; over-limit *successes* |
| Lending | `blockedWithdraws` | Proves the over-limit probe was actually attempted |
| Vault | `ghostPpsHighWater`, `ghostLossBudget`, `ghostPpsFloor/Ceil` | Monotonicity with declared losses; per-call band for "no fee-sized jump" |
| AMM | `ghostKHighWater` (normalised), `ghostMinSwapRatio`, `ghostKDecreaseSeen` | Plain `k` breaks on LP ops; normalise by `L²` |
| Staking | `ghostRpt[u]`, `ghostAccrued[u]`, `ghostClaimed[u]`, `ghostFunded`, `flashRewards` | A reference integral of `∫ balance·d(rewardPerToken)` is the only honest way to check reward debt |

Rules that save an afternoon:

- **Snapshot before, sync after, every actor the call touches.** `liquidate` changes the
  *borrower's* rows, `transfer` settles *both* sides, `warp` accrues for *everyone*.
  Missing one is the #1 cause of "ghost drifted" failures.
- **A ghost that only moves in the direction you want is not a ghost.** If you recompute
  it from contract state at the end of the call, delete it — it can no longer disagree.
- **Express a band in bps, not wei.** `pps` moves are relative. Absolute-wei bands either
  false-positive at small TVL or go blind at large TVL.
- **Declare allowances explicitly.** Every legitimate single-call price move (yield,
  fee, declared loss) gets its own ghost term. The invariant is then "no move beyond
  what was declared", which is exactly what an auditor wants to argue in a report.

---

## 4. The classic trap: handlers that revert on every call

Symptom: `reverts: 16000` in the invariant table, every invariant green, and the
campaign found nothing. This is the single most common way adopted harnesses lie.

Three fixes, in order of value:

1. **Bound by the protocol's own limits.** Query `maxWithdraw`, `maxRedeem`,
   `getUserAccountData`, `getAmountsOut`, `balanceOf`. The fuzzer then explores *inside*
   the feasible region instead of bouncing off `require`.
2. **`try/catch` and count.** Reverts become data (`rejectedCalls`), not lost calls. If
   `rejectedCalls > 10 × successes`, print the top selector and fix that binding — do not
   tune the invariant.
3. **Seed each binding in `setUp` and assert the counters.** `assertGt(handler.swapCalls(), 0)`
   fails loudly when a binding is dead, instead of leaving a green suite that tested
   nothing.

Related traps, each with a one-line fix:

- **`vm.prank` eaten by argument evaluation.** `vm.prank(x); pool.f(a, target.balanceOf(b))`
  consumes the prank on the view call; the state call runs as the test contract:
  `ERC20: insufficient allowance`. Read the value into a local first.
- **`vm.prank` inside `try`.** `try pool.f()` after `vm.prank` works, but a second call in
  the same block needs `startPrank`/`stopPrank`. This repo's handler uses `startPrank` in a
  modifier.
- **Time never moves.** Interest, reward accrual and funding windows need a `warp(seconds)`
  binding; otherwise half the state space is unreachable.
- **Liquidations unreachable.** No funded liquidator, or a price that never moves enough.
  Fund the liquidator, bound the price move to ±90 %, and liquidate in the handler after
  moving it (see §5).
- **Invariant true by construction.** `x == x`, `balanceOf ≥ 0`, `Σ floor(claim) ≤ reserve`.
  Test it: mutate the contract, the invariant must fail. If it stays green, rewrite it.

---

## 5. Minute 45–55: keep the system in equilibrium

Price moves make otherwise-correct protocols "insolvent" in the accounting sense. If you
fuzz the oracle and the solvency invariant, you will get a false positive on the first
50 % crash.

Two legitimate options:

- **Keeper in the handler** (used by `lending/`): after any price move or time warp,
  liquidate everything liquidatable before returning. The invariant then says "the
  protocol's books are consistent", not "prices are safe". Document this in the README —
  it is an assumption, not a trick.
- **Declared-shortfall accounting**: keep the invariant but add the protocol's own
  bad-debt/loss number to the right-hand side, so a loss can only appear if it was booked.

The same idea applies to vaults (declared loss budget) and staking (funded budget): the
invariant is always "inside the declared allowance", never "magically unchanged".

---

## 6. Minute 55–60: make the suite prove itself

Before you show anyone a green run:

1. **Inject the bug.** Comment out the check/transfer/fee the invariant exists to protect.
   Confirm red, and copy the shrunk sequence into the README.
2. **Revert, confirm green.** Paste both outputs. A harness that has never been red is
   unvalidated.
3. **Read the call table** (`forge test -vv` prints per-selector calls/reverts). Every
   binding you care about must have non-zero calls; total reverts should be a small
   fraction.
4. **Re-run with a different seed** (`--fuzz-seed`) to confirm it is not a one-off.

---

## 7. Per-shape binding cheat sheet

| | Target | Bindings | Ghosts | Traps specific to the shape |
| --- | --- | --- | --- | --- |
| **Lending** | `Pool`, `cToken`, `Comptroller` | `supply`, `withdraw`, `borrow`, `repay`, `liquidate`, `movePrice`, `warp`, over-limit probes | Σ debt/collateral, bad debt delta, over-limit successes, blocked attempts | Keeper after price moves; per-account vs aggregate health; bad debt must be *declared*; interest index makes `totalBorrows == Σ debt` approximate |
| **Vault 4626** | Vault proxy, plus the strategy's `report`/`harvest` | `deposit`, `mint`, `withdraw`, `redeem`, share `transfer`, yield, loss | pps high-water, loss budget, per-call bps band, rejected calls | Fees retained in the vault amplify pps moves when a whale exits — either pay fees out or widen the band deliberately; virtual-share vaults break the exact conversion identity |
| **AMM** | Pair (accounting) or router (routing) | `swapExact*`, `addLiquidity`, `removeLiquidity`, `sync`, token-hook toggles | normalised k, min swap ratio, k-decrease flag | Plain `k` breaks on LP add/remove — normalise by `L²`; `k` monotonicity does not prove a fee is charged, assert the quote too; donations must be `sync`ed |
| **Staking** | Rewards contract / gauge, share token | `stake`, `withdraw`, `getReward`, `notifyRewardAmount`, `transfer`, `warp`, `flashStake` probe | reference integral per user, funded, claimed, flash probe | Tick before *and* after every action; measure claims as balance deltas; both ends of a transfer must settle; duration/period-finish boundaries |

---

## 8. Copy-paste skeleton

```solidity
contract Handler is Test {
    Target immutable target;
    address[] actors;
    address currentActor;

    // ghosts
    uint256 public calls;      uint256 public rejected;
    uint256 public overLimitSucceeded;

    modifier useActor(uint256 seed) {
        currentActor = actors[bound(seed, 0, actors.length - 1)];
        vm.startPrank(currentActor);
        _;
        vm.stopPrank();
    }

    function action(uint256 actorSeed, uint256 amount) external useActor(actorSeed) {
        uint256 limit = target.maxUsefulAmount(currentActor);      // ask, never guess
        amount = bound(amount, 0, limit);
        uint256 pre = target.stateOf(currentActor);                // snapshot
        try target.action(amount) { calls++; } catch { rejected++; }
        _syncGhost(currentActor, pre);                             // delta
    }

    function overLimit(uint256 actorSeed, uint256 extra) external useActor(actorSeed) {
        uint256 limit = target.maxUsefulAmount(currentActor);
        try target.action(limit + bound(extra, 1, 1e18)) { overLimitSucceeded++; } catch {}
    }
}
```

```solidity
function setUp() public {
    /* deploy or fork target, mint to actors, approve */
    handler = new Handler(target, actors);
    targetContract(address(handler));
    handler.action(0, 1e18);      // seed every binding so counters are non-zero
}

function invariant_accountingHolds() public view { /* ghosts + target state */ }
function invariant_handlerExercised() public view { assertGt(handler.calls(), 0); }
```

---

## 9. When not to use this

Invariant fuzzing is poor at: arithmetic edge cases (use stateless `testFuzz` on the pure
function — this repo does that for `maxWithdraw`, previews and quotes), access control
(use a targeted test), reentrancy (use a dedicated attacker contract), and anything whose
oracle is the fuzzer's own assumption. Use it for accounting, ordering and authorization
*sequences* — the bugs that need three calls in the wrong order.
