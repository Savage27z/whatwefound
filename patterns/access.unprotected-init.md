# access.unprotected-init

**When to look for this:** the codebase has an `initialize()` (or any one-time bootstrap: `init`, `setup`, `bootstrap`, `__X_init`) and you need to know *who* gets to call it first, and whether the flag that says "already initialised" can be seen as false a second time.

## Shape of the bug

The bootstrap function that assigns `owner`, `admin`, `implementation`, `oracle`, treasury or the initial supply is callable more than once, or callable by anyone who front-runs the legitimate deployment. Concrete shapes: (a) the initializer sets `owner = msg.sender` and has no `initializer` modifier / no `require(!initialized)`; (b) the guard writes `initialized = true` but the *same slot* is also written by another function (or by a proxy upgrade that resets storage), so the flag reverts to false; (c) the proxy is deployed with empty calldata in one transaction and initialised in a later one (or via a separate `setXxx` call), leaving a window for `initialize` sniping; (d) the *implementation* behind a proxy is never initialised, so an attacker calls `initialize` on it and, in the case of `delegatecall`-based libraries (Parity), takes over the logic contract that every proxy shares; (e) an `initWallet`-style function on a library that a wallet delegatecalls into.

## Where it lives

- Proxied contracts (transparent/UUPS/beacon), clones from factories (`Clones.clone` + `initialize` in a later tx)
- Wallet libraries and libraries used with `delegatecall` (Parity `WalletLibrary`)
- Vaults / gauges / staking pools created by a factory (`deploy()` returns clone; owner set via `initialize`)
- Governance: `Timelock`/`Governor` initialized separately from deployment (Audius 2022)
- Upgradeable tokens with `mint` in the initializer
- Diamonds: `init` facet that must be `diamondCut` in atomically

## Smell list

1. `function initialize(...) public` with no `initializer`, `reinitializer`, or `require(!initialized)` — especially when the body writes `owner = msg.sender`.
2. `initialized` / `initializing` booleans read but the write is conditional on a value attacker can influence (`require(initialized == false)` where the flag is also settable by a public setter).
3. Factory that does `new Proxy(); ... ; proxy.initialize(args)` across two transactions, or emits an event for an off-chain bot to initialise.
4. UUPS implementation contract whose constructor does not call `_disableInitializers()` — the implementation's storage is live and its `upgradeTo` is then reachable.
5. `initWallet(address[] owners, uint required, uint daylimit)`-style function on a library contract with no `if (msg.sender != address(this)) revert`.
6. Initializer assigns `admin` from a function argument that is `address(0)`-allowed (`require(admin != address(0))` missing) — then `onlyAdmin` is dead and anyone can call `_setImplementation`.
7. `initialize` present in more than one contract of the inheritance chain (linearisation decides which runs; the other may be re-runnable).
8. Storage layout of the proxy changed by an upgrade so the `_initialized` slot reads from a different variable.

## Grep / search strings

```bash
rg -n --glob '*.sol' 'function\s+(initialize|init|__\w+_init|setup|bootstrap)\s*\('
rg -n --glob '*.sol' -U 'function\s+initialize\s*\([^)]*\)\s*(public|external)' | rg -v 'initializer|reinitializer|require\(\s*!\s*\w*initial'
rg -n --glob '*.sol' 'initialized\s*=\s*true|_initialized\s*=|_disableInitializers'
rg -n --glob '*.sol' 'owner\s*=\s*msg\.sender' --stats -g '!lib/**'
rg -n --glob '*.sol' 'function initWallet|function initMultiowned|function initDaylimit'
rg -n --glob '*.sol' 'Clones\.clone|cloneDeterministic|new \w+\(\);' # clone-then-init in a later tx
```

## Invariants to break

1. `assert(owner() != address(0xBEEF))` after the attacker calls `initialize(...)` on the deployed address (and on the implementation address).
2. `assert(initialized == true)` immediately after deployment — i.e. deployment is atomic w.r.t. initialisation (no state where `initialized == false` is observable by a third party).
3. `assert(slot0OfImplementationIsDisabled)` — calling `upgradeTo` on the implementation from an EOA must revert.
4. `assert(token.totalSupply() == expectedInitialSupply)` after any non-deployer call to the initializer (no second mint).

## Attack recipe

1. Enumerate deployment transactions for the target (factory events, `ContractCreation`); find the proxy address and the implementation (`EIP-1967` slot `0x360894a13ba1a3210667c828492db98dca3e2076cc3735a920a3ca505d382bbc`).
2. Call `initialize()` (or the bootstrap selector from the verified ABI) on both addresses from a fresh EOA. If it reverts with "already initialized", read the `_initialized` slot with `eth_getStorageAt` and test the cross-contract case: some deployments initialise the proxy but not the implementation.
3. If the call succeeds and sets `owner = msg.sender`, you are the owner: use `onlyOwner` functions to `upgradeToAndCall` a drainer, or to `mint` and dump, or to `setImplementation`.
4. For a two-transaction deployment, race it: watch the mempool for the proxy deploy (`CREATE`) and immediately send `initialize()` with a higher gas price in the same block, before the factory's second call.
5. For library-style wallets (Parity pattern), call `initWallet([attacker],1,0)` on the *library*, then `execute()` a transfer of the wallet's balance.

## False positives

- `initializer` modifier present from OpenZeppelin, or a `require(_initialized < 2)`/`initialized` guard that semgrep cannot see because it lives in a base contract.
- The initializer is `internal` and only reachable from the constructor.
- Deployment is atomic (constructor + `initialize` in the constructor, or `Clones.cloneAndInitialize`-style with the init call in the same transaction) and the function is `onlyFactory`.
- Contract is a non-upgradeable singleton whose `initialize` is protected by `require(msg.sender == deployer)` where the deployer has already renounced.
- `__gap`/storage check confirms the `_initialized` slot cannot be reused.

## Confirmed examples

1. **Parity multisig, 2017-07-19** (Ethereum, ~153k ETH). Every wallet was a `delegatecall` proxy into a shared `WalletLibrary`. `WalletLibrary.initWallet()` had no access control, so an attacker called `initWallet([attacker], 1, 0)`, became the sole owner of the library, and then called `execute()` to move funds out of each wallet that had not yet initialised or that trusted the library. https://blog.openzeppelin.com/on-the-parity-wallet-multisig-hack-405a8c12e8f7
2. **Parity multisig freeze, 2017-11-06** (Ethereum, ~514k ETH frozen). A user calling `initWallet` on the library (to re-take ownership of a wallet) triggered the library's `initMultiowned` which, with `owners.length == 1`, executed `selfdestruct` of the library; every proxy delegating to it became a live account with no code and its funds froze. Same missing-init-guard root cause, second failure mode. https://blog.openzeppelin.com/parity-wallet-hack-revisited-25d734b0f16d
3. **Audius governance, 2022-07-23** (Ethereum, ~$6M AUDIO). The governance contract's initialisation was re-executed after a contract migration left the initialised flag unset; the attacker called `initialize()` to install themselves as guardian, then passed a proposal that transferred 18M AUDIO from the treasury. https://rekt.news/audius-rekt
