# Foundry stateful invariant suites (6)

forge 1.10.1, solc 0.8.24, forge-std v1.18.0. Each suite pairs a handler contract
(installed with `targetContract(address(handler))` so only handler functions are fuzzed)
with an assertion-based invariant (`assertLe`/`assertTrue`/`assertFalse`) over the exact
same property as the Echidna suite of the same name.

```console
PROPERTY       VARIANT  VERDICT  COUNTEREXAMPLE
------------------------------------------------------------------------------
ERC4626        ERC4626Red FAIL     first-depositor attack profitable: 2 > 1]
ERC4626        ERC4626Green PASS     none
Lending        LendingRed FAIL     book insolvent: debt > collateral]
Lending        LendingGreen PASS     none
AMM            AmmRed   FAIL     k decreased: value leaked from the pool: 999999999999999999000000000000000000000000000000 < 10000000000000000000000000000000000000000
AMM            AmmGreen PASS     none
Rewards        RewardsRed FAIL     pool owes more than it holds: 1998000000000000000 > 1000000000000000000]
Rewards        RewardsGreen PASS     none
Access         AccessRed FAIL     non-deployer wrote privileged state]
Access         AccessGreen PASS     none
Oracle         OracleRed FAIL     stale price served to consumer]
Oracle         OracleGreen PASS     none
```

`[invariant] runs = 256, depth = 64` in `foundry.toml`. Handlers `bound()` their inputs
so that random values land in the valid domain and the sequence space is reachable.

## ERC-4626 inflation — `invariant_attacker_no_profit`

```console
$ forge test --match-contract ERC4626RedTest
[FAIL: first-depositor attack profitable: 2 > 1]
Suite result: FAILED. 0 passed; 1 failed

$ forge test --match-contract ERC4626GreenTest
Suite result: ok. 1 passed; 0 failed; 0 skipped; finished in 542.83ms (541.72ms CPU time)
```

## Lending solvency — `invariant_debt_covered`

```console
$ forge test --match-contract LendingRedTest
[FAIL: book insolvent: debt > collateral]
Suite result: FAILED. 0 passed; 1 failed

$ forge test --match-contract LendingGreenTest
Suite result: ok. 1 passed; 0 failed; 0 skipped; finished in 439.61ms (438.51ms CPU time)
```

## AMM invariant — `invariant_k_non_decreasing`

```console
$ forge test --match-contract AmmRedTest
[FAIL: k decreased: value leaked from the pool: 999999999999999999000000000000000000000000000000 < 1000000000000000000000000000000000000000000000000]
Suite result: FAILED. 0 passed; 1 failed

$ forge test --match-contract AmmGreenTest
Suite result: ok. 1 passed; 0 failed; 0 skipped; finished in 355.98ms (354.97ms CPU time)
```

## Reward accounting — `invariant_rewards_backed`

```console
$ forge test --match-contract RewardsRedTest
[FAIL: pool owes more than it holds: 1998000000000000000 > 1000000000000000000]
Suite result: FAILED. 0 passed; 1 failed

$ forge test --match-contract RewardsGreenTest
Suite result: ok. 1 passed; 0 failed; 0 skipped; finished in 447.79ms (446.72ms CPU time)
```

## Access control — `invariant_only_deployer_writes`

```console
$ forge test --match-contract AccessRedTest
[FAIL: non-deployer wrote privileged state]
Suite result: FAILED. 0 passed; 1 failed

$ forge test --match-contract AccessGreenTest
Suite result: ok. 1 passed; 0 failed; 0 skipped; finished in 193.34ms (192.38ms CPU time)
```

## Oracle staleness — `invariant_no_stale_quote`

```console
$ forge test --match-contract OracleRedTest
[FAIL: stale price served to consumer]
Suite result: FAILED. 0 passed; 1 failed

$ forge test --match-contract OracleGreenTest
Suite result: ok. 1 passed; 0 failed; 0 skipped; finished in 260.76ms (259.81ms CPU time)
```
