# Public archive RPC reality check — DeFiHackLabs replay

Measured on 2026-12-14 from a cloud Ubuntu 24.04 box, `forge 1.10.1 (7c15a1dd0c 2026-11-26)`,
against `SunWeb3Sec/DeFiHackLabs` @ `b1425ac3f288e39240d32ea577fe7bb1e1c48f55` (2026-12-12).

Everything below is an observation from this machine, not documentation copy. Re-probe
before trusting it; free endpoints change weekly.

## Setup from scratch (what this machine did)

```bash
git clone https://github.com/SunWeb3Sec/DeFiHackLabs ~/.capy/work/DeFiHackLabs
cd ~/.capy/work/DeFiHackLabs && git submodule update --init --depth 1   # lib/forge-std is required
curl -sL https://foundry.paradigm.xyz | bash && ~/.foundry/bin/foundryup # forge 1.10.1 here
/workspace/out/replay/replay.sh atk                                      # smoke test: BSC, block 22,102,838
```

`replay.sh` appends `[profile.replay.rpc_endpoints]` to the repo's `foundry.toml` on first run if it
is missing (idempotent). That table is what maps every fork alias — `mainnet`, `bsc`, `arbitrum`,
… — to `${REPLAY_RPC_<CHAIN>}`, and it is the only reason per-attempt endpoint rotation has any
effect. `--rpc-url` alone will **not** override an alias.

Exit codes: `0` pass, `2` ran-and-failed, `3` no usable fork RPC, `4` target not found,
`5` compile failure. Every run ends with one `REPLAY_RESULT {json}` line so a driver can
collect results without parsing human output.

## How "archive" was actually tested

`cast block <n>` succeeding proves nothing. Pruned nodes happily serve old **headers** and
only fail on old **state**. Every endpoint was probed with a deep state read:

```bash
# ETH at block 15,460,093 — WETH storage slot 3
cast storage 0xC02aaA39b223FE8D0A0e5C4F27eAD9083C756Cc2 3 --block 15460093 --rpc-url $RPC
# BSC at block 22,102,838 — WBNB storage slot 3
cast storage 0xbb4CdB9CBd36B01bD1cBaEBF2De08d9173bc095c 3 --block 22102838 --rpc-url $RPC
```

A `0x…` 32-byte word back = archive state present. `missing trie node`, `historical state …
is pruned`, `Archive requests require …`, `403`, or `Unauthorized` = not usable for replay.

## Endpoint scoreboard

### Ethereum mainnet — probe block 15,460,093

| Endpoint | State read | Notes |
|---|---|---|
| `https://eth.drpc.org` | **OK** (71 ms) | Primary. Survives long runs; 429s under sustained load, recovers. |
| `https://eth-mainnet.public.blastapi.io` | **OK** (112 ms) | Fast, but 429s quickly when hammered. |
| `https://gateway.tenderly.co/public/mainnet` | **OK** | Public gateway; not load-tested here. |
| `https://eth-pokt.nodies.app` | **OK** (63 ms) | Works for ETH, but the BSC/other nodies endpoints need a paid plan. |
| `https://rpc.flashbots.net` | **OK** (92 ms) | Archive works; do not use for anything that must not be a "private tx" style relay — fine for `eth_call`/`debug_trace`. |
| `https://eth.llamarpc.com` | FAIL | `HTTP 525` (TLS handshake) on this network — completely dead, not a rate limit. |
| `https://rpc.ankr.com/eth` | FAIL | `-32000 Unauthorized: You must authenticate your request with an API key`. Ankr is no longer keyless. |
| `https://1rpc.io/eth` | FAIL | Headers OK, `-32000: historical state … is pruned`. |
| `https://ethereum-rpc.publicnode.com` | FAIL | `403 Archive requests require a paid plan`; also `pruned history unavailable: requested 15460093, earliest available 15500000`. |
| `https://eth.merkle.io` | FAIL | `429` on every attempt, then `Max retries exceeded`. |
| `https://cloudflare-eth.com` | FAIL | `-32603 Internal error` on historical state. |
| `https://eth.blockpi.network/v1/rpc/public` | FAIL | `HTTP 404`. |
| `https://endpoints.omniatech.io/v1/eth/mainnet/public` | FAIL | `HTTP 521`. |

### BSC — probe block 22,102,838

| Endpoint | State read | Notes |
|---|---|---|
| `https://bsc-mainnet.public.blastapi.io` | **OK** (97 ms) | Primary. **429s after roughly 13 consecutive fork tests** in one batch, then needs ~4–30 s of backoff. |
| `https://bsc.meowrpc.com` | **OK** (325 ms) | Secondary; slower but absorbs spill-over from blastapi. |
| `https://bsc.drpc.org` | FAIL | Header fetch works, chain does not: `failed to get block number: 22102838; older block with a non-archive node`, then `no available upstreams`. |
| `https://binance.llamarpc.com` | FAIL | `MPP HTTP request … error sending request` (endpoint gone). |
| `https://1rpc.io/bnb` | FAIL | 30 s timeout / `block 0x1514336 not found`. |
| `https://bsc-rpc.publicnode.com` | FAIL | `403 Archive requests require a paid plan`. |
| `https://bsc-pokt.nodies.app` | FAIL | `403 … requires a paid subscription plan`. |
| `https://bsc-dataseed.binance.org` | FAIL | `-32000: missing trie node` (pruned validator node). |
| `https://rpc.ankr.com/bsc` | FAIL | Unauthorized, needs key. |
| `https://bsc.blockrazor.xyz` | FAIL | `-32000: header not found`, then `Max retries`. |
| `https://bsc.blockpi.network/v1/rpc/public` | FAIL | `503`. |
| `https://bsc-dataseed2.ninicoin.io` | FAIL | `missing trie node`. |

### Other chains

| Chain | Endpoint | Result |
|---|---|---|
| Arbitrum | `https://arbitrum-one.public.blastapi.io` | **OK** @ 50,000,000 |
| Arbitrum | `arb1.arbitrum.io/rpc`, `1rpc.io/arb` | `missing trie node` |
| Arbitrum | `arbitrum.drpc.org` | `HTTP 400 Unknown state` |
| Arbitrum | `arbitrum-one-rpc.publicnode.com` | `403` archive |
| Polygon | `https://polygon.drpc.org` | **OK** @ 35,000,000 |
| Polygon | `polygon-rpc.com` | `401 API key disabled` |
| Polygon | `1rpc.io/matic` | `historical state … pruned` |
| Polygon | `polygon-mainnet.public.blastapi.io` | `403` |
| Optimism | `https://mainnet.optimism.io` | **OK** @ 100,000,000 |
| Optimism | `https://optimism.drpc.org` | **OK** |
| Optimism | `optimism-rpc.publicnode.com`, `optimism-mainnet.public.blastapi.io` | `403` archive |
| Base | `https://mainnet.base.org` | **OK** @ 10,000,000 |
| Base | `https://base.drpc.org`, `https://base-mainnet.public.blastapi.io` | **OK** |
| Base | `developer-access-mainnet.base.org` | endpoint gone |
| Base | `1rpc.io/base` | state pruned |
| Avalanche | `https://api.avax.network/ext/bc/C/rpc` | **OK** but slow — 10.1 s for a single storage read @ 30,000,000 |
| Avalanche | `avalanche.drpc.org` | `408` request timeout |
| Avalanche | `1rpc.io/avax/c`, `avalanche-c-chain-rpc.publicnode.com` | `block not found` at that depth |
| Gnosis | `https://rpc.gnosischain.com` | **OK** (291 ms) |
| Gnosis | `https://1rpc.io/gnosis` | **OK** (526 ms) |
| Fantom | `https://1rpc.io/ftm` | **OK** (1.3 s) — the only keyless archive found |
| Fantom | `rpc.ftm.tools`, `fantom-pokt.nodies.app` | `401` / paid plan |
| Linea | `https://linea.drpc.org` | **OK** — proven only by a passing replay (`Velocore_exp`, block 5,079,176); the storage probe at 5,079,176 was inconclusive, so trust the replay not the probe |

A note on method: `linea` and `optimism` were initially written off by the storage probe and then
turned out to work when an actual fork test ran (`Velocore_exp` on linea.drpc.org,
`NBLGAME_exp` on mainnet.optimism.io). **The only trustworthy test of an endpoint is a green
`forge test`, not a single `eth_getStorageAt`.**

Chains with **no** keyless archive found: `blast`, `mantle`, `zksync`, `celo`, `moonriver`,
`cronos`, `sei`, `citrea`. PoCs on those chains cannot be replayed without a key.

## Observed rate limiting

* **blastapi (ETH + BSC)**: burst of ~13 fork tests → sustained `429 Too Many Requests`.
  A single fork test issues 200–2000 `eth_getStorageAt`/`eth_getCode`/`eth_call`, so this is
  a *request budget*, not a run-count limit. Recovery within ~30 s at low submission rate.
* **drpc**: tolerant of ~10–20 fork tests per hour; returns `error code 1: no available
  upstreams to process a request` when its backends refuse, and `failed to get block number`
  when the requested block fell out of the free window.
* **1rpc / meowrpc / tenderly**: fewer 429s, higher per-request latency (0.3–1.3 s),
  which slows a test to 10–40 s of wall clock.
* **publicnode**: not a rate limit — a hard paywall on archive (`403`).

Practical rule that emerged: **one fork test per ~2 s**, rotate endpoint after every
fail, exponential backoff starting at 4 s capped at 64 s. `replay.sh` does this
(`REPLAY_ROUNDS`, default 3 rounds x endpoints).

## Adding an archive key (names only — never commit values)

Export any of these before running `replay.sh`; each overrides the public default for
that chain and disables rotation for it:

```
REPLAY_RPC_MAINNET      REPLAY_RPC_BSC          REPLAY_RPC_ARBITRUM
REPLAY_RPC_POLYGON      REPLAY_RPC_OPTIMISM     REPLAY_RPC_BASE
REPLAY_RPC_AVALANCHE    REPLAY_RPC_GNOSIS       REPLAY_RPC_FANTOM
REPLAY_RPC_LINEA        REPLAY_RPC_BLAST        REPLAY_RPC_MANTLE
REPLAY_RPC_ZKSYNC       REPLAY_RPC_CELO         REPLAY_RPC_MOONRIVER
REPLAY_RPC_CRONOS       REPLAY_RPC_SEI
```

Typical providers and where the key lands (URL only, no env-quoting surprises):

* Alchemy — `https://eth-mainnet.g.alchemy.com/v2/<KEY>`
* Infura — `https://mainnet.infura.io/v3/<KEY>`
* QuickNode — `https://<name>.quiknode.pro/<KEY>/`
* Ankr — `https://rpc.ankr.com/eth/<KEY>`

If you prefer the conventional names, map them yourself; the harness does not read
`MAINNET_RPC_URL` or `ETH_RPC_URL` because those collide with what individual PoC files
read from the environment.

```bash
export REPLAY_RPC_MAINNET="https://eth-mainnet.g.alchemy.com/v2/$ALCHEMY_KEY"
export REPLAY_RPC_BSC="https://bsc-mainnet.g.alchemy.com/v2/$ALCHEMY_KEY"
./replay.sh atk
```

Endpoint resolution order inside `replay.sh`:
`$2 (cli arg)` → `REPLAY_RPC_<CHAIN>` → verified public list for that chain →
the alias in the repo's own `foundry.toml`.

## Repo-specific gotcha that masquerades as "RPC failure"

`forge test --match-path <one file>` still compiles **all** of `src/`, and upstream
DeFiHackLabs does not compile clean at `forge 1.10.1`:

```
src/test/2026-04/SaturnProtocol_exp.sol  Error (8936) Invalid character in string ("—" in console.log)
src/test/StableMath.sol                  Error (6275) @balancer-labs/v2-solidity-utils not installed
src/test/2024-05/TSURU_exp.sol           Error (7576) Undeclared identifier getFundingBal
src/test/2024-12/CloberDEX_exp.sol       Error (9097) Identifier already declared
src/test/2025-05/Corkprotocol_exp.sol    Error: Stack too deep
```

So a naive `forge test --match-path` reports `Compiler run failed` and looks like an
environment problem. `replay.sh` sets `FOUNDRY_SRC=src/test/<month>` and grows a `--skip`
list from the compiler's own `--> file:line` output until the build is clean. `--skip`
patterns must be repo-root-relative (`src/test/2024-12/CloberDEX_exp.sol`) or a basename;
`2024-12/CloberDEX_exp.sol` silently does nothing.
