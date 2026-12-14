#!/usr/bin/env bash
# Runs the scaffolding probes against the pre-patch sources kept in
# _audit/scaffolding/before and against the patched twins in
# vulnerable/<id> and safe/<id>-safe.
#
#   ./run.sh before   # the scaffolding exploits still land: every probe FAILS
#   ./run.sh after    # every exploit is blocked: every probe PASSES
#
# Each probe runs twice, once with the vulnerable twin's sources and once with
# the safe twin's, so the scaffolding defect is shown closed in both.
set -u
export PATH="$HOME/.foundry/bin:$PATH"
ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
PHASE="${1:-after}"

declare -A CASE=(
  [sentiment]=hv-sentiment-readonly-reentry
  [curve]=hv-curve-lock-mismatch
  [inverse]=hv-inverse-lp-spot-price
  [euler]=hv-euler-donate-self
  [hundred]=hv-hundred-empty-market
)

for name in sentiment curve inverse hundred euler; do
  for twin in vulnerable safe; do
    id="${CASE[$name]}"
    [ "$twin" = safe ] && id="$id-safe"
    if [ "$PHASE" = before ]; then
      ln -sfn "../before/${CASE[$name]}/$twin/src" "$ROOT/_audit/scaffolding/$name/src"
    else
      ln -sfn "../../../$twin/$id/src" "$ROOT/_audit/scaffolding/$name/src"
    fi
    echo "=============== $name / $twin ($PHASE)"
    (cd "$ROOT" && forge test --root "_audit/scaffolding/$name" -vv 2>&1 | grep -E "^\[(PASS|FAIL)|Suite result|^  [a-z]")
  done
done
