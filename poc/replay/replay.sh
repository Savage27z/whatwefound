#!/usr/bin/env bash
# replay.sh — reproducible fork replay for DeFiHackLabs PoCs over PUBLIC archive RPCs.
#
# Usage:
#   ./replay.sh <test-file-or-protocol-slug> [rpc-url]
#
#   <test-file-or-protocol-slug>  path (src/test/2022-10/ATK_exp.sol), basename
#                                 (ATK_exp.sol), or slug (atk, atk-exp, ATK_exp).
#   [rpc-url]                     override endpoint selection (disables rotation).
#
# Env:
#   REPLAY_REPO          repo checkout (default ~/.capy/work/DeFiHackLabs)
#   REPLAY_RPC_<CHAIN>   override the endpoint for one chain, e.g.
#                        REPLAY_RPC_BSC="https://bsc-mainnet.g.alchemy.com/v2/$KEY"
#   REPLAY_FORK_BLOCK    force the fork block, overriding source parsing
#   REPLAY_TIMEOUT       per-attempt forge timeout, seconds (default 600)
#   REPLAY_ROUNDS        RPC rotation rounds (default 3)
#   REPLAY_NO_ISOLATE=1  compile the whole project instead of auto-isolating
#   REPLAY_QUIET=1       suppress forge output, print only the result line
#
# Emits one machine-readable line at the end:
#   REPLAY_RESULT {"id","path","test","chain","block","block_expr","rpc_used",
#                  "duration_s","status","notes"}
# Exit codes: 0 passed | 2 test ran and failed | 3 no usable fork RPC |
#             4 target not found | 5 compile failure
#
# Why the machinery below exists:
#  * `forge test` compiles ALL of src, and the upstream repo does not compile as
#    a whole (4 unrelated broken files). We therefore narrow FOUNDRY_SRC to the
#    target's month directory and, if a *sibling* file still breaks the build,
#    add that file to `--skip` until the build is clean (see add_skips_for_errors).
#  * Tests call vm.createSelectFork("bsc", N) with an *alias*, which forge
#    resolves from foundry.toml; --rpc-url never overrides an alias. The repo's
#    `replay` profile maps every alias to ${REPLAY_RPC_<ALIAS>}, which is how a
#    per-attempt endpoint rotation actually takes effect.
#  * Public archive endpoints rate-limit hard (HTTP 429 / "no available
#    upstreams"). Rotation + exponential backoff is required for reliability.
set -uo pipefail
export PATH="$PATH:$HOME/.foundry/bin"

REPO="${REPLAY_REPO:-$HOME/.capy/work/DeFiHackLabs}"
TARGET="${1:-}"
USER_RPC="${2:-}"

if [ -z "$TARGET" ]; then
    sed -n '3,20p' "${BASH_SOURCE[0]}" | sed 's/^# \{0,1\}//'
    exit 4
fi
[ -d "$REPO" ] || { echo "error: repo not found at $REPO (set REPLAY_REPO)" >&2; exit 4; }
command -v forge >/dev/null 2>&1 || { echo "error: forge not on PATH (run foundryup)" >&2; exit 5; }

# Verified public archive endpoints, preference order (see RPC.md).
rpc_candidates() {
    local chain="$1" upper ov
    upper="$(echo "$chain" | tr 'a-z' 'A-Z')"
    eval "ov=\${REPLAY_RPC_${upper}:-}"
    if [ -n "$ov" ]; then printf '%s\n' "$ov"; return; fi
    case "$chain" in
        mainnet|ethereum) printf '%s\n' \
            "https://eth.drpc.org" \
            "https://eth-mainnet.public.blastapi.io" \
            "https://gateway.tenderly.co/public/mainnet" \
            "https://eth-pokt.nodies.app" \
            "https://rpc.flashbots.net" ;;
        bsc) printf '%s\n' \
            "https://bsc-mainnet.public.blastapi.io" \
            "https://bsc.meowrpc.com" ;;
        arbitrum) printf '%s\n' "https://arbitrum-one.public.blastapi.io" ;;
        polygon) printf '%s\n' "https://polygon.drpc.org" ;;
        optimism) printf '%s\n' "https://mainnet.optimism.io" "https://optimism.drpc.org" ;;
        base) printf '%s\n' \
            "https://mainnet.base.org" \
            "https://base.drpc.org" \
            "https://base-mainnet.public.blastapi.io" ;;
        avalanche) printf '%s\n' "https://api.avax.network/ext/bc/C/rpc" ;;
        gnosis) printf '%s\n' "https://rpc.gnosischain.com" "https://1rpc.io/gnosis" ;;
        fantom) printf '%s\n' "https://1rpc.io/ftm" ;;
        *) : ;;
    esac
}

# ---------------------------------------------------------------- resolve target
RESOLVED="$(python3 - "$REPO" "$TARGET" <<'PY'
import json, os, re, sys
repo, target = sys.argv[1], sys.argv[2]
test_root = os.path.join(repo, "src", "test")

cands = []
if os.path.isfile(target):
    cands = [os.path.abspath(target)]
elif os.path.isfile(os.path.join(repo, target)):
    cands = [os.path.abspath(os.path.join(repo, target))]
else:
    want = target.lower()
    for dirpath, _d, files in os.walk(test_root):
        for f in files:
            if not f.endswith(".sol"):
                continue
            stem = f[:-4].lower()
            if want in (f.lower(), stem, stem.replace("_exp", "")):
                cands.append(os.path.join(dirpath, f))
    if not cands:
        flat = want.replace("_", "").replace("-", "")
        for dirpath, _d, files in os.walk(test_root):
            for f in files:
                if f.endswith(".sol") and flat in f[:-4].lower().replace("_", "").replace("-", ""):
                    cands.append(os.path.join(dirpath, f))
        cands.sort(key=lambda p: (not p.endswith("_exp.sol"), len(p)))
if not cands:
    print(json.dumps({"error": "not_found"}))
    sys.exit(0)

path = cands[0]
src = open(path, encoding="utf-8", errors="replace").read()

fork_re = re.compile(r"createSelectFork\s*\(\s*([^,()]+?)\s*(?:,\s*([^;]+?)\s*)?\)\s*;", re.S)
alias = {
    "mainnet": "mainnet", "eth": "mainnet", "ethereum": "mainnet", "bsc": "bsc",
    "binance": "bsc", "arbitrum": "arbitrum", "arb": "arbitrum", "polygon": "polygon",
    "matic": "polygon", "optimism": "optimism", "op": "optimism", "base": "base",
    "avalanche": "avalanche", "avax": "avalanche", "fantom": "fantom", "ftm": "fantom",
    "gnosis": "gnosis", "linea": "linea", "blast": "blast", "mantle": "mantle",
    "zksync": "zksync", "celo": "celo", "moonriver": "moonriver", "cronos": "cronos",
    "sei": "sei",
}

def resolve_str(expr):
    e = expr.strip()
    lit = re.fullmatch(r"""["']([^"']+)["']""", e)
    if lit:
        return lit.group(1)
    m = re.search(rf"\b{re.escape(e)}\b\s*=\s*[\"'`]([^\"'`]+)[\"'`]", src)
    return m.group(1) if m else None

def chain_of(expr):
    v = resolve_str(expr)
    if v is None or v.startswith(("http", "ws")):
        return None
    return alias.get(v.lower(), v.lower())

def const(name):
    for pat in (rf"\b{re.escape(name)}\b\s*=\s*([0-9][0-9_]*)",
                rf"\b{re.escape(name)}\b\s*=\s*uint256\(\s*([0-9][0-9_]*)\s*\)"):
        m = re.search(pat, src)
        if m:
            return int(m.group(1).replace("_", ""))
    return None

NUM = r"([0-9][0-9_]*)"

def numeric(expr):
    # NOTE: underscores are only stripped from *digit literals*; stripping them from the
    # whole expression silently corrupts identifiers (ATTACK_BLOCK -> ATTACKBLOCK).
    e = expr.strip().split("//")[0].strip().rstrip(")")
    m = re.fullmatch(rf"{NUM}\s*([-+])\s*{NUM}", e)
    if m:
        a, op, b = int(m.group(1).replace("_", "")), m.group(2), int(m.group(3).replace("_", ""))
        return a + b if op == "+" else a - b
    m = re.fullmatch(NUM, e)
    if m:
        return int(m.group(1).replace("_", ""))
    m = re.fullmatch(rf"([A-Za-z_]\w*)\s*([-+])\s*{NUM}", e)
    if m:
        base = const(m.group(1))
        off = int(m.group(3).replace("_", ""))
        return None if base is None else (base + off if m.group(2) == "+" else base - off)
    return const(e)

chain = block = block_expr = tx_hash = None
for m in fork_re.finditer(src):
    c = chain_of(m.group(1))
    bexpr = (m.group(2) or "").strip()
    if chain is None and c:
        chain = c
    if block is None and tx_hash is None and bexpr:
        if re.fullmatch(r"0x[0-9a-fA-F]{64}", bexpr):
            tx_hash = bexpr
        else:
            n = numeric(bexpr)
            if n:
                block, block_expr = n, bexpr
    if chain and (block or tx_hash):
        break

# Some PoCs fork a range and then move within the test: cheats.rollFork(17_220_892).
if block is None and tx_hash is None:
    m = re.search(r"rollFork\s*\(\s*([0-9][0-9_]*)\s*\)", src)
    if m:
        block, block_expr = int(m.group(1).replace("_", "")), "rollFork(" + m.group(1) + ")"

tests = list(dict.fromkeys(re.findall(r"function\s+(test\w*)\s*\(", src)))
print(json.dumps({
    "path": os.path.relpath(path, repo), "chain": chain, "block": block,
    "block_expr": block_expr, "tx_hash": tx_hash, "tests": tests,
    "month": os.path.basename(os.path.dirname(path)),
    "stem": os.path.basename(path)[:-4],
}))
PY
)"

if echo "$RESOLVED" | grep -q '"not_found"'; then
    echo "error: no test file matched '$TARGET' under $REPO/src/test" >&2
    exit 4
fi

jget() { python3 -c 'import json,sys;v=json.loads(sys.argv[1]).get(sys.argv[2]);print("" if v is None else (v if not isinstance(v,list) else ",".join(v)))' "$RESOLVED" "$1"; }
REL_PATH="$(jget path)"; CHAIN="$(jget chain)"; BLOCK="$(jget block)"
BLOCK_EXPR="$(jget block_expr)"; TESTS_CSV="$(jget tests)"; MONTH="$(jget month)"; STEM="$(jget stem)"

[ -n "${REPLAY_FORK_BLOCK:-}" ] && { BLOCK="$REPLAY_FORK_BLOCK"; BLOCK_EXPR="env:REPLAY_FORK_BLOCK"; }

TIMEOUT="${REPLAY_TIMEOUT:-600}"
ROUNDS="${REPLAY_ROUNDS:-3}"
LOGDIR="${REPLAY_LOGDIR:-$HOME/.capy/work/replay-logs}"
mkdir -p "$LOGDIR"
LOGFILE="$LOGDIR/${STEM}-$(date +%s).log"

# ---------------------------------------------------------------- profile bootstrap
# The harness rotates endpoints through [profile.replay.rpc_endpoints], which maps every
# fork alias to ${REPLAY_RPC_<CHAIN>}. A fresh clone of the upstream repo does not have it,
# and --rpc-url alone cannot override an alias, so add it when it is missing (idempotent).
ensure_profile() {
    local toml="$REPO/foundry.toml"
    [ -f "$toml" ] || return 0
    grep -q "profile.replay.rpc_endpoints" "$toml" && return 0
    {
        printf '\n[profile.replay.rpc_endpoints]\n'
        for a in mainnet bsc arbitrum polygon optimism base avalanche gnosis fantom linea blast mantle celo moonriver cronos sei zksync; do
            printf '%s = "${REPLAY_RPC_%s}"\n' "$a" "$(echo "$a" | tr 'a-z' 'A-Z')"
        done
    } >> "$toml"
    echo "note: added [profile.replay.rpc_endpoints] to $toml" >&2
}
ensure_profile

# ---------------------------------------------------------------- endpoint setup
if [ "${REPLAY_NO_ISOLATE:-0}" = "1" ]; then export FOUNDRY_SRC="src"; else export FOUNDRY_SRC="src/test/$MONTH"; fi
export FOUNDRY_PROFILE="${FOUNDRY_PROFILE:-replay}"

RPC_SRC=""
if [ -n "$USER_RPC" ]; then
    RPC_SRC="$USER_RPC"
elif [ -n "$CHAIN" ]; then
    RPC_SRC="$(rpc_candidates "$CHAIN")"
    if [ -z "$RPC_SRC" ]; then
        RPC_SRC="$(python3 - "$REPO" "$CHAIN" <<'PY'
import re, sys
try:
    txt = open(sys.argv[1] + "/foundry.toml").read()
except OSError:
    sys.exit(0)
m = re.search(rf"^{re.escape(sys.argv[2])}\s*=\s*[\"']([^\"']+)[\"']", txt, re.M)
if m:
    print(m.group(1))
PY
)"
    fi
fi
mapfile -t RPCS < <(printf '%s\n' "$RPC_SRC" | sed '/^$/d' | awk '!seen[$0]++')

if [ ${#RPCS[@]} -eq 0 ]; then
    echo "error: no RPC candidate for chain '$CHAIN' (unresolved fork alias ${BLOCK_EXPR:-}; pass an rpc-url as \$2)" >&2
    exit 3
fi

for c in mainnet ethereum bsc arbitrum polygon optimism base avalanche gnosis fantom; do
    up="$(echo "$c" | tr 'a-z' 'A-Z')"
    first="$(rpc_candidates "$c" | head -1)"
    eval "export REPLAY_RPC_${up}=\"\${REPLAY_RPC_${up}:-$first}\""
done

# ---------------------------------------------------------------- compile (isolated)
declare -a SKIPS=()
skip_args() { for s in "${SKIPS[@]:-}"; do [ -n "$s" ] && printf -- '--skip\n%s\n' "$s"; done; }

preflight() {
    local round out
    for round in 1 2 3 4 5 6 7 8; do
        mapfile -t sa < <(skip_args)
        out="$( cd "$REPO" && timeout "$TIMEOUT" forge build "${sa[@]}" 2>&1 )"
        if ! grep -qE '^Error \(([0-9]{3,4})\)|^Error: Compiler (run failed|error)|ParserError|Stack too deep' <<<"$out"; then
            printf '%s' "$out" > "$LOGFILE.build"
            return 0
        fi
        local parse_py="$LOGDIR/.parse_err.py"
        cat > "$parse_py" <<'PY'
import re, sys
txt = sys.stdin.read()
# Walk line by line: a "-->" line belongs to the nearest preceding diagnostic.
# "Stack too deep" arrives as a bare "Error: Compiler error" without an (NNNN) code,
# so track the diagnostic kind instead of splitting on the numbered headers.
seen = []
mode = None
for line in txt.splitlines():
    if re.match(r"^Warning \(\d+\)", line) or line.startswith("Warning:"):
        mode = "warn"
    elif re.match(r"^Error \(\d+\)", line) or line.startswith("Error:"):
        mode = "err"
    m = re.match(r"^\s*-->\s+(\S+?):\d+", line)
    if m and mode == "err":
        p = m.group(1)
        if p not in seen:
            seen.append(p)
for p in seen:
    print(p)
PY
        mapfile -t newfiles < <(printf '%s' "$out" | python3 "$parse_py")
        [ ${#newfiles[@]} -eq 0 ] && { printf '%s' "$out" > "$LOGFILE.build"; return 5; }
        local added=0
        for f in "${newfiles[@]}"; do
            [ "$f" = "$REL_PATH" ] && continue   # never skip the target itself
            SKIPS+=("$f"); added=1
        done
        [ "$added" -eq 0 ] && { printf '%s' "$out" > "$LOGFILE.build"; return 5; }
    done
    return 5
}

preflight; RC=$?
if [ "$RC" -ne 0 ]; then
    echo "compile error in $REL_PATH (unskippable)" >&2
    grep -E '^Error \(' -A3 "$LOGFILE.build" 2>/dev/null | head -20 >&2
    printf 'REPLAY_RESULT %s\n' "$(python3 - "$REL_PATH" "$STEM" "$TESTS_CSV" "$CHAIN" "$BLOCK" "" 0 compile_error "see $LOGFILE.build" "$BLOCK_EXPR" <<'PY'
import json, sys
p, stem, tests, chain, block, rpc, dur, status, notes, bexpr = sys.argv[1:11]
print(json.dumps({"id": stem.lower().replace("_exp", "").replace("_", "-"), "path": p,
 "test": "testExploit" if "testExploit" in (tests or "").split(",") else (tests or "").split(",")[0],
 "chain": (chain or "unknown").replace("mainnet", "ethereum"),
 "block": int(block) if block.isdigit() else None, "block_expr": bexpr, "rpc_used": rpc,
 "duration_s": int(dur), "status": status, "notes": notes}))
PY
)"
    exit 5
fi

# ---------------------------------------------------------------- run
MATCH=(--match-path "$REL_PATH")
if [ -n "$TESTS_CSV" ] && [ "${REPLAY_ALL_TESTS:-0}" != "1" ] && echo ",$TESTS_CSV," | grep -q ",testExploit,"; then
    MATCH+=(--match-test "testExploit")
fi
FORK=()
if [ -n "$BLOCK" ] && [ "$BLOCK" != "None" ]; then FORK+=(--fork-block-number "$BLOCK"); fi

rpc_ok() { timeout 20 cast block-number --rpc-url "$1" >/dev/null 2>&1; }

status="error"; rpc_used=""; backoff=4
declare -a notes_arr=()
start_ts=$(date +%s)

for round in $(seq 1 "$ROUNDS"); do
    for rpc in "${RPCS[@]}"; do
        rpc_used="$rpc"
        if [ -n "$CHAIN" ]; then
            up="$(echo "$CHAIN" | tr 'a-z' 'A-Z')"
            eval "export REPLAY_RPC_${up}=\"\$rpc\""
            [ "$CHAIN" = "mainnet" ] && export REPLAY_RPC_ETHEREUM="$rpc"
        fi
        mapfile -t sa < <(skip_args)
        ( cd "$REPO" && timeout "$TIMEOUT" forge test "${MATCH[@]}" "${FORK[@]}" \
            --rpc-url "$rpc" "${sa[@]}" -vv ) >"$LOGFILE" 2>&1
        rc=$?
        out="$(cat "$LOGFILE")"

        if grep -qE "Suite result: ok" <<<"$out" && ! grep -q "Suite result: FAILED" <<<"$out"; then
            status="pass"; break 2
        fi
        if grep -qiE "Compiler run failed|^Error \([0-9]{3,4}\)|ParserError|Stack too deep" <<<"$out"; then
            status="compile_error"; break 2
        fi
        if grep -qiE "missing trie node|historical state|not available for block|pruned history|Archive requests|no state found for block|Unknown state|non-archive node|state .* is pruned" <<<"$out"; then
            notes_arr+=("$rpc:not-archive"); continue
        fi
        if grep -qiE "429|rate limit|too many requests|Max retries exceeded|request timeout|error code 408|502 Bad|503 Service|525|error sending request|no available upstreams|Temporary internal|failed to get block number" <<<"$out"; then
            notes_arr+=("$rpc:rate-limited")
            sleep "$backoff"; backoff=$((backoff * 2)); [ "$backoff" -gt 64 ] && backoff=64
            continue
        fi
        if grep -qiE "No tests match|no test match|No files changed, compilation skipped$" <<<"$out" && ! grep -q "Suite result" <<<"$out"; then
            status="no_tests"; break 2
        fi
        if grep -q "Suite result: FAILED" <<<"$out" || grep -qE "\[FAIL" <<<"$out"; then
            status="test_failed"; break 2
        fi
        if [ "$rc" = "124" ]; then notes_arr+=("$rpc:timeout"); continue; fi
        status="error"
    done
done

dur=$(( $(date +%s) - start_ts ))
[ "${REPLAY_QUIET:-0}" != "1" ] && tail -n 22 "$LOGFILE" 2>/dev/null
notes="$(IFS=';'; echo "${notes_arr[*]:-}")"
printf 'REPLAY_RESULT %s\n' "$(python3 - "$REL_PATH" "$STEM" "$TESTS_CSV" "$CHAIN" "$BLOCK" "$rpc_used" "$dur" "$status" "$notes" "$BLOCK_EXPR" <<'PY'
import json, sys
p, stem, tests, chain, block, rpc, dur, status, notes, bexpr = sys.argv[1:11]
print(json.dumps({"id": stem.lower().replace("_exp", "").replace("_", "-"), "path": p,
 "test": "testExploit" if "testExploit" in (tests or "").split(",") else (tests or "").split(",")[0],
 "chain": (chain or "unknown").replace("mainnet", "ethereum"),
 "block": int(block) if block.isdigit() else None, "block_expr": bexpr, "rpc_used": rpc,
 "duration_s": int(dur), "status": status, "notes": notes}))
PY
)"

case "$status" in
    pass) exit 0 ;; test_failed) exit 2 ;; compile_error) exit 5 ;; *) exit 3 ;;
esac
