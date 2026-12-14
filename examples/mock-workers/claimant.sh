#!/bin/sh
# A worker that wrote a failing test and states the fix. This is what a real worker returns.
PROMPT=$(cat)
TARGET=$(printf '%s' "$PROMPT" | sed -n 's|^\(/[^ ]*\)$|\1|p' | head -1)
cat >/dev/null
printf '%s' '{"class":"oracle.decimal-mismatch","title":"price() hardcodes 1e10 against an 18-decimal feed","claim":"collateral is overvalued 1e10x so the whole asset pool can be borrowed","test":"test/Exploit.t.sol","patch":"fixes/decimal.patch","tvl_at_risk":1000000}'
