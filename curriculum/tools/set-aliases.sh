#!/usr/bin/env bash
# Rewrite a foundry.toml so the DeFiHackLabs tests' fork aliases ("mainnet", "bsc", "base",
# "polygon", "avalanche", "arbitrum", "optimism") resolve to endpoints you control.
#
# Usage:
#   export ETH_RPC_URL=https://... BSC_RPC_URL=https://... BASE_RPC_URL=https://... \
#          POLYGON_RPC_URL=https://... AVAX_RPC_URL=https://... ARB_RPC_URL=https://...
#   ./set-aliases.sh /path/to/DeFiHackLabs/foundry.toml
#
# Any alias whose variable is unset keeps a placeholder, so the file stays valid TOML.
set -euo pipefail

TOML="${1:-foundry.toml}"
[ -f "$TOML" ] || { echo "no such file: $TOML" >&2; exit 1; }

BLOCK="$(mktemp)"
{
  printf '\n[rpc_endpoints]\n'
  printf 'mainnet = "%s"\n'   "${ETH_RPC_URL:-<set-ETH_RPC_URL>}"
  printf 'bsc = "%s"\n'       "${BSC_RPC_URL:-<set-BSC_RPC_URL>}"
  printf 'base = "%s"\n'      "${BASE_RPC_URL:-<set-BASE_RPC_URL>}"
  printf 'polygon = "%s"\n'   "${POLYGON_RPC_URL:-<set-POLYGON_RPC_URL>}"
  printf 'avalanche = "%s"\n' "${AVAX_RPC_URL:-<set-AVAX_RPC_URL>}"
  printf 'arbitrum = "%s"\n'  "${ARB_RPC_URL:-<set-ARB_RPC_URL>}"
  printf 'optimism = "%s"\n'  "${OP_RPC_URL:-<set-OP_RPC_URL>}"
} > "$BLOCK"

python3 - "$TOML" "$BLOCK" <<'PY'
import sys
toml, blockfile = sys.argv[1], sys.argv[2]
out, skipping = [], False
for line in open(toml):
    if line.strip() == '[rpc_endpoints]':
        skipping = True
        continue
    if skipping and line.lstrip().startswith('['):
        skipping = False
    if not skipping:
        out.append(line)
out.append(open(blockfile).read())
open(toml, 'w').write(''.join(out))
PY

rm -f "$BLOCK"
echo "rewrote [rpc_endpoints] in $TOML:"
sed -n '/^\[rpc_endpoints\]/,/^$/p' "$TOML"
