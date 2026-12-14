#!/usr/bin/env bash
# Re-run every detector against its red and green example and capture the raw CLI output.
# Usage: ./run_detectors.sh   (requires: pip install -e . && solc-select use 0.8.24)
set -uo pipefail
cd "$(dirname "$0")"

SLITHER=${SLITHER:-slither}
mkdir -p runs

PAIRS=(
  "dd-missing-access-control:missing_access_control"
  "dd-unchecked-transfer:unchecked_transfer"
  "dd-delegatecall-injection:delegatecall_injection"
  "dd-tx-origin-auth:tx_origin_auth"
  "dd-unprotected-initializer:unprotected_initializer"
  "dd-missing-slippage:missing_slippage"
  "dd-unsafe-approve:unsafe_approve"
  "dd-reentrancy-no-cei:reentrancy_no_cei"
)

printf '%-32s %-10s %s\n' DETECTOR VARIANT RESULTS | tee runs/summary.txt
printf '%s\n' "----------------------------------------------------------------" | tee -a runs/summary.txt

for pair in "${PAIRS[@]}"; do
  det=${pair%%:*}
  case=${pair##*:}
  for variant in Vulnerable Safe; do
    log="runs/${det#dd-}-${variant}.log"
    {
      echo "\$ slither --detect ${det} examples/${case}/${variant}.sol"
      echo
      $SLITHER --detect "${det}" "examples/${case}/${variant}.sol" 2>&1
      echo
      echo "[exit=$?]"
    } > "$log"
    n=$(grep -o '[0-9]* result(s) found' "$log" | head -1 | cut -d' ' -f1)
    printf '%-32s %-10s %s\n' "$det" "$variant" "${n:-0} result(s)" | tee -a runs/summary.txt
  done
done
