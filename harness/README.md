# Invariant fuzzing harnesses — four protocol shapes

Executable, deliberately-broken-then-fixed Foundry invariant harnesses you can adopt in
an hour. Each project is self-contained: mocks, a handler with ghost variables,
invariants, stateless boundary tests, and a README that says what each invariant means,
what it does not catch, and how to point it at a real protocol.

**Start here:** [`ADOPTION.md`](ADOPTION.md) — the 60-minute graft procedure and the traps
(handlers that revert on every call, `vm.prank` eaten by argument evaluation, ghost drift
from internal accrual, invariants that are true by construction).

| Project | Shape | Invariants | Demonstrated bug → red |
| --- | --- | --- | --- |
| [`lending/`](lending/README.md) | money market: collateral, debt, oracle, liquidation, interest, bad debt | 6 | withdraw health check deleted → `cannotWithdrawOrBorrowBeyondAllowance`, `protocolSolvency` |
| [`vault4626/`](vault4626/README.md) | ERC-4626 with entry/exit fees, donations, fee-on-transfer token, rounding | 5 | fee-on-transfer amount credited instead of received → `noSingleTxMoveBeyondFee`, `sharePriceMonotonicExceptDeclaredLoss` |
| [`amm/`](amm/README.md) | constant product pool, 30 bps fee, hookable token | 6 | swap fee removed → `swapsChargeTheFee` (k invariants stay green — by design) |
| [`staking/`](staking/README.md) | reward-per-share staking with transferable shares | 5 | receiver settlement dropped on transfer → `rewardDebtMatchesReferenceAccrual`, `claimableNeverExceedsFunding` |

## Run everything

```bash
# Foundry 1.10.1
curl -L https://foundry.paradigm.xyz | bash && foundryup

cd lending   && forge build && forge test -vv   # 6 passing, invariants 256 runs × 64 depth
cd ../vault4626 && forge build && forge test -vv # 7 passing
cd ../amm       && forge build && forge test -vv # 7 passing
cd ../staking   && forge build && forge test -vv # 7 passing
```

`forge-std` v1.9.7 is vendored under each `lib/` so the projects build offline.

Each invariant campaign is `runs = 256`, `depth = 64` → 16 384 calls,
`fail_on_revert = false`, and every invariants contract also asserts that each binding
succeeded at least once (`invariant_handlerExercisedEveryPath`), so a green run cannot be
green because the handler did nothing.

## Layout of a project

```
<shape>/
├── foundry.toml               [invariant] runs/depth/fail_on_revert, [fuzz] runs
├── README.md                  invariant semantics · blind spots · porting guide · recorded red/green
├── src/                       the mock system under test
└── test/
    ├── handler/<X>Handler.sol bindings + ghost variables
    ├── <X>Invariants.t.sol    invariants + reached-path assertions
    └── <X>Unit.t.sol          stateless fuzz on exact boundaries (maxWithdraw ± 1 wei, quotes, round trips)
```

## Reproducing a red run

Each README's "Recorded demonstration" section shows the exact one-line mutation and the
output. To reproduce, apply the mutation shown, run
`forge test --mc <X>InvariantsTest`, then `git checkout` the file. The minified failing
call sequence is printed by Foundry's shrinker and is usually 2–3 calls.
