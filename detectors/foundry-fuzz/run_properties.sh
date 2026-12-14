#!/usr/bin/env bash
# Red/green run of every Foundry stateful invariant suite.
# Red runs are expected to FAIL (exit != 0), green runs to PASS.
set -uo pipefail
cd "$(dirname "$0")"

FORGE=${FORGE:-forge}
mkdir -p runs
: > runs/summary.txt
printf '%-14s %-8s %-8s %s\n' PROPERTY VARIANT VERDICT "COUNTEREXAMPLE" | tee -a runs/summary.txt
printf '%.0s-' {1..78} | tee -a runs/summary.txt; echo | tee -a runs/summary.txt

SUITES=(
  "ERC4626:ERC4626RedTest:ERC4626GreenTest"
  "Lending:LendingRedTest:LendingGreenTest"
  "AMM:AmmRedTest:AmmGreenTest"
  "Rewards:RewardsRedTest:RewardsGreenTest"
  "Access:AccessRedTest:AccessGreenTest"
  "Oracle:OracleRedTest:OracleGreenTest"
)

for entry in "${SUITES[@]}"; do
  IFS=':' read -r name red green <<<"$entry"
  for c in "$red" "$green"; do
    log="runs/${c}.log"
    $FORGE test --match-contract "$c" -vv > "$log" 2>&1
    rc=$?
    if grep -q "Suite result: ok" "$log"; then verdict=PASS; else verdict=FAIL; fi
    ex=$(grep -m1 -oE "\[FAIL: [^]]*\]" "$log" | cut -c8-140)
    printf '%-14s %-8s %-8s %s\n' "$name" "${c%Test}" "$verdict" "${ex:-none}" | tee -a runs/summary.txt
  done
done
