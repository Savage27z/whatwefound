# Echidna property suites (6)

Echidna 2.4.0 binary release, solc 0.8.24. Each suite is a directory with
`targets/Red.sol` (deliberately broken), `targets/Green.sol` (fixed), and `echidna.yaml`.
Run all of them with `./run_all.sh`; raw output lands in `runs/`.

```console
SUITE                  TARGET VERDICT  CALLS
------------------------------------------------------------
erc4626-inflation      VaultRed FAIL     60
erc4626-inflation      VaultGreen PASS     50040
lending-solvency       LendingRed FAIL     80
lending-solvency       LendingGreen PASS     20000
amm-invariant          AmmRed FAIL     100
amm-invariant          AmmGreen PASS     20000
reward-accounting      RewardsRed FAIL     80
reward-accounting      RewardsGreen PASS     20000
access-control         AccessRed FAIL     40
access-control         AccessGreen PASS     20000
oracle-staleness       OracleRed FAIL     5880
oracle-staleness       OracleGreen PASS     20000
```

Two design notes that matter for reproducibility:

* Amount parameters are clamped with `%` inside the contracts. Echidna's raw 256-bit
  values otherwise fail every `require` and the fuzzer never reaches the state of
  interest — with clamping, random call sequences actually execute.
* The ERC-4626 property tolerates 1 wei of integer dust; without it the fixed vault fails
  for the trivial reason that `1 * (1e12+1) / 1e18 == 0`.

## erc4626-inflation — ERC-4626 first-depositor inflation

`echidna_attacker_no_profit`: replays deposit-1-wei → donate → victim deposit → attacker redeem on a fresh instance and requires the attacker's PnL to stay within 1 wei of dust.

```console
$ cd erc4626-inflation && echidna targets/Red.sol --contract VaultRed --config echidna.yaml
[2026-12-14 14:22:37.04] [Worker 0] Test echidna_attacker_no_profit falsified!
  Call sequence:
VaultRed.attack(71996962110397818168772239584673095287470004734220561964061612179318669776225,0) from: 0x0000000000000000000000000000000000010000 Time delay: 127251 seconds Block delay: 4896
VaultRed.deposit(54593793304862881924623640734599200047738192866884308574083208142602328564721) from: 0x0000000000000000000000000000000000020000 Time delay: 518325 seconds Block delay: 6721
VaultRed.donate(802) from: 0x0000000000000000000000000000000000010000 Time delay: 360624 seconds Block delay: 23722
VaultRed.donate(41173270628078070852007661383260151201249196173692946752426569884650648489088) from: 0x0000000000000000000000000000000000030000 Time delay: 407328 seconds Block delay: 58783
VaultRed.attack(13457082511155338447611401256725630141961026638452518554266173698339918415816,1979197571138152806034054955344490313838474913614803693705926176279234997801) from: 0x0000000000000000000000000000000000030000 Time delay: 547623 seconds Block delay: 60364
[2026-12-14 14:22:37.06] [Worker 1] Test limit reached. Stopping.
[2026-12-14 14:22:37.24] [Worker 0] Test limit reached. Stopping.
[2026-12-14 14:22:37.24] [status] tests: 1/1, fuzzing: 60/50000, values: [], cov: 0, corpus: 0, gas/s: 0
echidna_attacker_no_profit: failed!💥  
  Reason: ReturnFalse

$ cd erc4626-inflation && echidna targets/Green.sol --contract VaultGreen --config echidna.yaml
echidna_attacker_no_profit: passing
Unique instructions: 0
Unique codehashes: 0
Corpus size: 0
Seed: 3966199412216733906
Total calls: 50040
```

## lending-solvency — Lending book solvency

`echidna_debt_is_covered`: for every tracked actor, debt never exceeds collateral.

```console
$ cd lending-solvency && echidna targets/Red.sol --contract LendingRed --config echidna.yaml
[2026-12-14 14:22:44.28] [Worker 1] Test echidna_debt_is_covered falsified!
  Call sequence:
LendingRed.faucet(71234296533094138976620429431044606077036710749458983646941076615772942560033) from: 0x0000000000000000000000000000000000030000 Time delay: 350164 seconds Block delay: 4223
LendingRed.repay(23425346412497455545516116834749663904890923193190732016157850052768458050894) from: 0x0000000000000000000000000000000000010000 Time delay: 314875 seconds Block delay: 35200
LendingRed.withdrawCollateral(4303166265259606906760622543642840251466765721041678272952004225578685905928) from: 0x0000000000000000000000000000000000030000 Time delay: 577017 seconds Block delay: 47075
LendingRed.depositCollateral(9998) from: 0x0000000000000000000000000000000000010000 Time delay: 136393 seconds Block delay: 5022
LendingRed.borrow(24652061557754767773790852293300092703063711404536134228411143412949681084309) from: 0x0000000000000000000000000000000000030000 Time delay: 188205 seconds Block delay: 43889
LendingRed.faucet(4677378277426713376465222024353214256495258655435608256969063254100608603962) from: 0x0000000000000000000000000000000000010000 Time delay: 112444 seconds Block delay: 9997
LendingRed.withdrawCollateral(96000140194157268377108141203724009816484593367832250625342542269181704067860) from: 0x0000000000000000000000000000000000030000 Time delay: 312373 seconds Block delay: 8447
LendingRed.withdrawCollateral(76797627912938543495719090531057606694351399888982342141983612720660739624872) from: 0x0000000000000000000000000000000000030000 Time delay: 127 seconds Block delay: 27404
LendingRed.faucet(109364116459565573259189483479356026365264742480537211220996122412911704365770) from: 0x0000000000000000000000000000000000010000 Time delay: 9998 seconds Block delay: 58562
LendingRed.withdrawCollateral(7497) from: 0x0000000000000000000000000000000000010000 Time delay: 275394 seconds Block delay: 18429

$ cd lending-solvency && echidna targets/Green.sol --contract LendingGreen --config echidna.yaml
echidna_debt_is_covered: passing
Unique instructions: 0
Unique codehashes: 0
Corpus size: 0
Seed: 7052854302155587086
Total calls: 20000
```

## amm-invariant — Constant-product AMM invariant

`echidna_k_non_decreasing`: reserveA*reserveB never falls across a swap.

```console
$ cd amm-invariant && echidna targets/Red.sol --contract AmmRed --config echidna.yaml
[2026-12-14 14:22:52.16] [Worker 1] Test echidna_k_non_decreasing falsified!
  Call sequence:
AmmRed.swapAForB(115792089237316195423570985008687907853269984665640563039457584007913129639936) Time delay: 431074 seconds Block delay: 12053
[2026-12-14 14:22:52.16] [Worker 0] Test echidna_k_non_decreasing falsified!
  Call sequence:
AmmRed.swapAForB(45859477282002771731064129993825528096348720300636887533009149755758153503422) Time delay: 67960 seconds Block delay: 16089
[2026-12-14 14:22:52.18] [Worker 1] Test limit reached. Stopping.
[2026-12-14 14:22:52.65] [Worker 0] Test limit reached. Stopping.
[2026-12-14 14:22:52.65] [status] tests: 1/1, fuzzing: 100/20000, values: [], cov: 0, corpus: 0, gas/s: 0
echidna_k_non_decreasing: failed!💥  
  Reason: ReturnFalse
  Call sequence:

$ cd amm-invariant && echidna targets/Green.sol --contract AmmGreen --config echidna.yaml
echidna_k_non_decreasing: passing
Unique instructions: 0
Unique codehashes: 0
Corpus size: 0
Seed: 1700287679364720364
Total calls: 20000
```

## reward-accounting — Reward pool solvency

`echidna_rewards_fully_backed`: the sum of pending rewards never exceeds the pool's funded balance.

```console
$ cd reward-accounting && echidna targets/Red.sol --contract RewardsRed --config echidna.yaml
[2026-12-14 14:22:56.21] [Worker 1] Test echidna_rewards_fully_backed falsified!
  Call sequence:
RewardsRed.updatePool() from: 0x0000000000000000000000000000000000030000 Time delay: 174 seconds Block delay: 5
RewardsRed.unstake(115792089237316195423570985008687907853269984665640564039457583007913129639939) from: 0x0000000000000000000000000000000000030000 Time delay: 485 seconds Block delay: 2
RewardsRed.stake(31270166022216188963405909670459785464660589497865638137178991150403379133268) from: 0x0000000000000000000000000000000000030000 Time delay: 3 seconds Block delay: 10
RewardsRed.updatePool() from: 0x0000000000000000000000000000000000010000 Time delay: 525 seconds Block delay: 15
[2026-12-14 14:22:56.22] [Worker 0] Test limit reached. Stopping.
[2026-12-14 14:22:58.05] [Worker 1] Test limit reached. Stopping.
[2026-12-14 14:22:58.05] [status] tests: 1/1, fuzzing: 80/20000, values: [], cov: 0, corpus: 0, gas/s: 1073366
echidna_rewards_fully_backed: failed!💥  
  Reason: ReturnFalse
  Call sequence:

$ cd reward-accounting && echidna targets/Green.sol --contract RewardsGreen --config echidna.yaml
echidna_rewards_fully_backed: passing
Unique instructions: 0
Unique codehashes: 0
Corpus size: 0
Seed: 2982804255265857989
Total calls: 20000
```

## access-control — Access control on privileged setters

`echidna_only_deployer_writes`: the last account to write a privileged slot is always the deployer.

```console
$ cd access-control && echidna targets/Red.sol --contract AccessRed --config echidna.yaml
[2026-12-14 14:23:00.80] [Worker 1] Test echidna_only_deployer_writes falsified!
  Call sequence:
AccessRed.setPaused(true) Time delay: 444463 seconds Block delay: 46422
[2026-12-14 14:23:00.81] [Worker 0] Test limit reached. Stopping.
[2026-12-14 14:23:00.81] [Worker 1] Test limit reached. Stopping.
[2026-12-14 14:23:00.81] [status] tests: 1/1, fuzzing: 40/20000, values: [], cov: 0, corpus: 0, gas/s: 0
echidna_only_deployer_writes: failed!💥  
  Reason: ReturnFalse
  Call sequence:
    AccessRed.setPaused(false)
Unique instructions: 0
Unique codehashes: 0

$ cd access-control && echidna targets/Green.sol --contract AccessGreen --config echidna.yaml
echidna_only_deployer_writes: passing
Unique instructions: 0
Unique codehashes: 0
Corpus size: 0
Seed: 1408876523364404609
Total calls: 20000
```

## oracle-staleness — Oracle staleness

`echidna_quote_reverts_when_stale`: whenever the feed is older than MAX_STALENESS, `quote()` must revert.

```console
$ cd oracle-staleness && echidna targets/Red.sol --contract OracleRed --config echidna.yaml
[2026-12-14 14:23:03.58] [Worker 0] Test echidna_quote_reverts_when_stale falsified!
  Call sequence:
OracleRed.poke(29043309024460618594719850296146741692954503110097965184713259151563169552834) from: 0x0000000000000000000000000000000000010000
OracleRed.poke(3598) from: 0x0000000000000000000000000000000000010000 Time delay: 663 seconds Block delay: 25
OracleRed.poke(72444052478048347915322811302816785086831358569925448283240989710074113484299) from: 0x0000000000000000000000000000000000020000 Time delay: 6041 seconds Block delay: 25
OracleRed.poke(102531808928336061764580703534317886482792496360098347283745861446805877174679) from: 0x0000000000000000000000000000000000020000 Time delay: 511 seconds Block delay: 26
OracleRed.poke(115409944578279520723031219844222375468603964727815706155067695552568259833912) from: 0x0000000000000000000000000000000000020000 Time delay: 287 seconds Block delay: 25
OracleRed.poke(82364258280975281163159738250257083141232460376813313354348376865637901941925) from: 0x0000000000000000000000000000000000030000 Time delay: 4414 seconds Block delay: 26
OracleRed.poke(115792089237316195423570985008687907853269984665640564039457584007913129636339) from: 0x0000000000000000000000000000000000030000 Time delay: 1281 seconds Block delay: 15
OracleRed.poke(26453887143644096650631027251753752281753318443002229796407643453776883879474) from: 0x0000000000000000000000000000000000030000
OracleRed.poke(3093752717920581483410233216403264665862942217451333905675740687149689733267) from: 0x0000000000000000000000000000000000030000 Time delay: 1506 seconds Block delay: 26
OracleRed.poke(49720137902468457185614993493439617245837479713435270821297595346714448664037) from: 0x0000000000000000000000000000000000030000 Time delay: 6768 seconds Block delay: 23

$ cd oracle-staleness && echidna targets/Green.sol --contract OracleGreen --config echidna.yaml
echidna_quote_reverts_when_stale: passing
Unique instructions: 0
Unique codehashes: 0
Corpus size: 0
Seed: 7944090485442567783
Total calls: 20000
```
