#!/usr/bin/env bash
# Run every Echidna suite against its red and green target, capturing raw output.
# Requires echidna 2.4.x on PATH and solc 0.8.24 (solc-select or --solc).
set -uo pipefail
cd "$(dirname "$0")"

ECHIDNA=${ECHIDNA:-echidna}
mkdir -p runs
: > runs/summary.txt

SUITES=(
  "erc4626-inflation:VaultRed:VaultGreen"
  "lending-solvency:LendingRed:LendingGreen"
  "amm-invariant:AmmRed:AmmGreen"
  "reward-accounting:RewardsRed:RewardsGreen"
  "access-control:AccessRed:AccessGreen"
  "oracle-staleness:OracleRed:OracleGreen"
)

printf '%-22s %-6s %-8s %s\n' SUITE TARGET VERDICT "CALLS" | tee -a runs/summary.txt
printf '%.0s-' {1..60} | tee -a runs/summary.txt; echo | tee -a runs/summary.txt

for entry in "${SUITES[@]}"; do
  IFS=':' read -r suite red green <<<"$entry"
  for variant in "$red" "$green"; do
    file=Red.sol
    [ "$variant" = "$green" ] && file=Green.sol
    log="runs/${suite}-${variant}.log"
    ( cd "$suite" && $ECHIDNA "targets/$file" --contract "$variant" --config echidna.yaml 2>&1 ) > "$log"
    verdict=$(grep -oE "(passing|failed!)" "$log" | head -1)
    calls=$(grep -oE "Total calls: [0-9]+" "$log" | head -1 | awk '{print $3}')
    [ "$verdict" = "failed!" ] && verdict=FAIL || verdict=PASS
    printf '%-22s %-6s %-8s %s\n' "$suite" "$variant" "$verdict" "${calls:-0}" | tee -a runs/summary.txt
  done
done
