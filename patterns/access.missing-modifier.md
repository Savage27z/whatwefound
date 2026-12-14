# access.missing-modifier

**When to look for this:** any state-changing function whose name reads like an admin verb (`set*`, `mint`, `burn`, `sweep`, `upgrade*`, `initialize`, `setOracle`, `setFee`) and whose body has no `require(msg.sender == ...)` and no role modifier.

## Shape of the bug

A privileged entrypoint is declared `external`/`public` and the caller check is absent, conditional, or applied to a *different* function than the one that moves the money. Three variants dominate: (a) the guard exists on the "user" path but not on the "admin" path added later (`rescueTokens`, `setHarvestPath`, `setFee`); (b) the check exists but is evaluated after the state write, so a same-transaction callback sees the new state before the revert; (c) authority is delegated to an address variable (`owner`, `admin`, `implementation`) that never verifies the address is an EOA or a known contract, so anyone who can place code at that address inherits the role.

## Where it lives

- ERC20/BEP20 tokens: `mint`, `burn`, `setMinter`, `addBlacklist`, `setTax`
- Vaults / strategies: `sweep`, `rescueTokens`, `setFee`, `setHarvestPath`, `setStrategy`, `emergencyWithdraw`, `migrate`
- Compound-fork money markets: `_setReserveFactor`, `_setCollateralFactor`, `_setCloseFactor`, `_setBorrowCap`, `_setPriceOracle`, `_setImplementation`, `_reduceReserves`
- Proxies / diamonds: `upgradeTo`, `upgradeToAndCall`, `diamondCut`, facet registration on non-UUPS bases
- Bridges: `setTrustedRemote`, `setFee`, `mint` on the destination side
- NFT / launchpad: `setMerkleRoot`, `setBaseURI`, `withdrawRaised`

## Smell list

1. `external`/`public` function whose body assigns to a storage variable that gates economics (`fee`, `oracle`, `collateralFactor`, `implementation`, `merkleRoot`) with no preceding guard statement.
2. The guard is `if (msg.sender != owner) { ... }` with an empty or logging-only body instead of `revert`.
3. `require(msg.sender == owner)` written *after* the state mutation — the mutation is reachable by reverting on a later statement inside a callback, or by an external call placed after it.
4. A modifier name that signals auth (`onlyOwner`, `onlyAdmin`, `auth`) is defined but never applied to the setter, e.g. applied to the sibling `withdraw` but not `setWithdrawer`.
5. Compound-fork CToken whose `_setImplementation` / `_setPendingAdmin` is `public` rather than `onlyAdmin`, or whose `admin` was set to an EOA in `initialize` and never transferred to the Comptroller.
6. `owner`/`admin` slot initialized to an address that is *predictable* (vanity `0x000...0000`, CREATE2-derived, `msg.sender` of the deploy tx) — see Wintermute 2022.
7. `delegatecall`/`call{value:}` inside a `public` function whose only gate is `tx.origin`.
8. `initialize`-style bootstrap function on the implementation contract that is callable after deployment (see `access.unprotected-init`).
9. Diamond facets registered with selectors that collide with the `diamondCut` selector, so the cut itself becomes callable.

## Grep / search strings

```bash
rg -n --glob '*.sol' 'function\s+(set|update|change|sweep|rescue|collect|withdraw|mint|burn|pause|unpause|upgrade|init|migrate|diamondCut)[A-Za-z0-9_]*\s*\('
rg -n --glob '*.sol' -U 'function\s+\w+\([^)]*\)\s*(public|external)[^{;]*\{' | rg -v 'only|require|revert|_checkRole'
rg -n --glob '*.sol' 'msg\.sender\s*==|msg\.sender\s*!='
rg -n --glob '*.sol' 'require\(tx\.origin|tx\.origin\s*=='
rg -n --glob '*.sol' 'function _set(Implementation|PriceOracle|CollateralFactor|ReserveFactor)'
rg -n --glob '*.sol' 'modifier\s+only\w+\s*\(\s*\)\s*\{\s*(_;|\})'   # empty / no-op modifier
```

## Invariants to break

1. `assert(totalSupply == supplyBefore)` after calling every `external` function from `address(0xBEEF)` that is not on the protocol's auth allowlist.
2. `assert(token.balanceOf(vault) == balanceBefore)` after an unauthorised `sweep`/`rescueTokens`/`withdraw` attempt from a fresh address.
3. For every setter `s`, `assert(eq(getter(s()), valueBefore))` when `s` is called by `address(this) != owner()`.
4. `assert(implementation == implBefore)` after a non-owner `upgradeTo` attempt (proxy storage slot read via `vm.load`).
5. `assert(!initialized)` for the implementation contract address after a direct call to `initialize` from an attacker EOA.

## Attack recipe

1. Diff the deployed ABI against the source verified on the explorer; every selector without a matching function in the audited version is a candidate.
2. For each candidate, `eth_call` from `address(0xdead)` and check for revert; then simulate from a full-balance attacker EOA with `eth_estimateGas`.
3. Classify the capability: mint → mint to attacker and dump into the deepest pool; fee setter → set 100% and trigger a volume-generating call; oracle setter → set a price 100x, borrow against it or liquidate the protocol's own position; `sweep`/`rescueTokens` → drain tokens held by the contract (especially user deposits); upgrade → deploy a contract whose `fallback` forwards `balanceOf` of every token to the attacker and `upgradeToAndCall` it.
4. If the guard is after the state write, structure the exploit as one transaction where the state is consumed by a reentrant call before the revert (see `reentrancy.cei-violation`).
5. Fund with a flash loan only if the capability requires capital (mint/oracle), then repay, unwind and bridge out.

## False positives

- The function is `internal`/`private`, or `external` but only ever called by a guarded function in the same contract (verify by `rg '\.setFee\('`).
- Guard is implemented in an inherited parent (`AccessControl`), in a base `_authorizeUpgrade`, or through `initializer`/`reinitializer` modifiers that semgrep cannot see across files.
- The contract is an implementation that is *never* deployed behind a proxy and has no funds (still note it — it is one proxy away from critical).
- Setter is intentionally permissionless and economically bounded (`setFee` with `require(newFee <= MAX_FEE)` and a timelock) — check the bound before flagging.
- `onlyProxy`/`notDelegated` style guard from OpenZeppelin upgrades: an EOA call to the implementation reverts by design.

## Confirmed examples

1. **Parity multisig wallet library, 2017-07-19** (Ethereum, ~153k ETH stolen across three wallets). `WalletLibrary.initWallet(address[],uint,address)` was a public function on the library that any caller could invoke to become the sole owner of any wallet delegating to it, then `execute` a transfer. Root cause: no caller check on the `initWallet`/`initMultiowned` pair. https://blog.openzeppelin.com/on-the-parity-wallet-multisig-hack-405a8c12e8f7
2. **Wintermute / Optimism, 2022-06-05** (Optimism, 20M OP ≈ $27.6M). The vesting contract's `onlyOwner` authority was assigned to an address Wintermute could not control; the attacker used `CREATE2` to deploy code at that exact address and, as "owner", called the vesting contract's admin functions. Guard present but the *identity* of the owner was never validated as an EOA or checked for code. https://rekt.news/wintermute-rekt
3. **Gala Games, 2024-05-20** (Ethereum, 5B GALA minted, ~$21.8M realised). An attacker who obtained a single admin key called the token's privileged `mint` function with no on-chain cap or multisig/timelock in front of it and dumped 592M GALA. Confirms the secondary smell: privileged mint gated by one address with no supply ceiling. https://rekt.news/gala-games-rekt
