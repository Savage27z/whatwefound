#!/usr/bin/env bash
# Runs the fresh attack suites in _audit/ against the pre-patch safe twins
# (_audit/baseline) and against the patched ones (safe/*-safe/src).
#
#   ./_audit/run_attacks.sh before   # expects the attacks to SUCCEED (tests fail)
#   ./_audit/run_attacks.sh after    # expects every attack to be BLOCKED (tests pass)
set -u
export PATH="$HOME/.foundry/bin:$PATH"
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
mode="${1:-after}"

declare -A CASES=(
  [inverse]=hv-inverse-lp-spot-price-safe
  [radiant]=hv-radiant-index-rounding-safe
  [hundred]=hv-hundred-empty-market-safe
  [euler]=hv-euler-donate-self-safe
  [curve]=hv-curve-lock-mismatch-safe
  [sentiment]=hv-sentiment-readonly-reentry-safe
)

for name in inverse radiant hundred euler curve sentiment; do
  link="$ROOT/_audit/$name/src"
  if [ "$mode" = before ] && [ -d "$ROOT/_audit/baseline/$name/src" ]; then
    ln -sfn "../baseline/$name/src" "$link"
  else
    ln -sfn "../../safe/${CASES[$name]}/src" "$link"
  fi
  echo "=============== $name ($mode)"
  (cd "$ROOT" && forge test --root "_audit/$name" --summary 2>&1 | grep -E "^\[(PASS|FAIL)|Suite result")
done
