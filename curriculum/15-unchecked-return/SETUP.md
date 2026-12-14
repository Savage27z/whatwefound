# Setup — Exercise 15

Everything here is copy-pasteable. No private keys, no paid endpoints, no addresses missing.

## 1. Toolchain

```bash
# Foundry (forge/cast/anvil). Verified here with forge 1.10.1.
curl -L https://foundry.paradigm.xyz | bash
source ~/.bashrc && foundryup
forge --version
```

## 2. Solver workspace

Do **not** work inside the answer repository. Create a clean project:

```bash
mkdir -p ~/work/15 && cd ~/work/15
forge init --no-git --no-commit .
# forge init already vendors forge-std; if you removed it:
# forge install foundry-rs/forge-std --no-commit
```

Your test file: `test/UncheckedReturnExploit.t.sol`.

## 3. RPC endpoint

The fork needs an **archive** endpoint that can serve state at block `52866121`. Export it as an environment variable; this curriculum never hardcodes a provider URL:

```bash
export BASE_RPC_URL="https://<your-archive-endpoint-for-base>"
```

Public archives rate-limit aggressively under parallel load, so pass `--compute-units-per-second 60 --fork-retry-backoff 2000` on every run; foundry caches responses, so a re-run after a throttle is cheap.

## 4. Fork the right block

```solidity
// test/UncheckedReturnExploit.t.sol
import "forge-std/Test.sol";

contract UncheckedReturnExploit is Test {
    function setUp() public {
        vm.createSelectFork(vm.envString("BASE_RPC_URL"), 52866121);
    }

    function testExploit() public {
        // your attack
    }
}
```

## 5. Run your single test

```bash
forge test --match-contract UncheckedReturnExploit -vvv \
  --fork-url "$BASE_RPC_URL" --compute-units-per-second 60 --fork-retry-backoff 2000 --evm-version cancun
```

## 6. Grader reproduction (answer key — graders only)

```bash
cd ~/work
git clone https://github.com/SunWeb3Sec/DeFiHackLabs.git && cd DeFiHackLabs
git submodule update --init --recursive

# The repo's tests fork by alias ("mainnet", "bsc", "base", …). Point the aliases at your own
# archive endpoints first (export ETH_RPC_URL, BSC_RPC_URL, BASE_RPC_URL, POLYGON_RPC_URL,
# AVAX_RPC_URL), then rewrite the repo's [rpc_endpoints] block:
bash set-aliases.sh foundry.toml

export BASE_RPC_URL="https://<your-archive-endpoint>"
forge test --contracts src/test/2026-10/SliceFundsModule_exp.sol -vvv \
  --fork-url "$BASE_RPC_URL" --compute-units-per-second 60 --fork-retry-backoff 2000 --evm-version cancun
```

`set-aliases.sh` ships next to this curriculum (`tools/set-aliases.sh`, copy it into the repo root). Pinned upstream commit used to verify this exercise: `b1425ac3f288e39240d32ea577fe7bb1e1c48f55` (2026-12-12).
