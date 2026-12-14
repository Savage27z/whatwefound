# access.delegatecall-injection

**When to look for this:** any `.delegatecall(` whose target or `data` is not a compile-time constant, especially inside a "multicall", "batch", "execute", "cross-chain handler", or "policy/plugin" function that runs with the protocol's own storage.

## Shape of the bug

`delegatecall` executes foreign code with the caller's storage, `msg.sender` and balance. If either the target address or the calldata is attacker-influenced, the attacker can run any function *in the protocol's context*: writing `owner`, `implementation`, `pendingAdmin`, token balances, or `selfdestruct`-ing the contract. Four recurring shapes: (a) a generic `execute(address target, bytes data)` reachable by users; (b) a cross-chain handler that `delegatecall`s into a stored `dataContract` with an attacker-chosen `_method` string, so the handler's own storage (keeper list, whitelist) is rewritten; (c) a "multicall" that strips `msg.sender` auth because each sub-call is `delegatecall`ed and the sub-call's `onlySelf` check is satisfied by the multicall contract; (d) a router/aggregator that lets the caller pass a `target` to swap through, so the router's own token approvals or balances are the target of the call.

## Where it lives

- Generic executors: `execute`, `batch`, `multicall`, `aggregate`, `tryBatchExec`, Diamond facets
- Cross-chain managers: `EthCrossChainManager._executeCrossChainTx`, `onMessage`, `handleMessage`, `executeProposal`
- Strategy/vault routers that swap via `target.call(...)`
- Plugin/policy systems (Safe modules, ERC-7579 executors)
- Wallet libraries and proxies (Parity `Wallet` -> `WalletLibrary`)
- Meta-transaction forwarders that `delegatecall` into a user-supplied "implementation"

## Smell list

1. `target.delegatecall(data)` where `target` comes from calldata/params, or from a mapping keyed by a caller-supplied id.
2. `abi.encodeWithSignature(_method, args)` where `_method` is a `string`/`bytes4` parameter — the attacker picks which function runs on the protocol's storage.
3. A `require(msg.sender == address(this))` or `msg.sender == owner` gate on a "sensitive" implementation that can be reached through a privileged intermediary — a router/manager that calls or delegatecalls into it with attacker-chosen calldata. The guard tests the *intermediary's* identity, which the attacker controls by construction.
4. `delegatecall` after only checking a `bool success` and not the returned data, so a silently-failing call leaves state half-written (see `logic.unchecked-return`).
5. Router/aggregator that calls `target.call(swapData)` with `target` from the user and has standing ERC20 approvals — attacker points `target` at the token contract (`transferFrom(router, attacker, bal)`).
6. `address(this).delegatecall` guarded only by `tx.origin`, or by an `onlyOwner` modifier that reads storage the delegatecall itself can overwrite.
7. The contract publishes `implementation` in a slot that any user function can write (see `access.unprotected-init`).
8. Solidity version < 0.5 without `success` check, where `delegatecall` failure is silent.
9. `selfdestruct`/`upgrade` reachable through the delegatecalling surface.

## Grep / search strings

```bash
rg -n --glob '*.sol' '\.delegatecall\(' 
rg -n --glob '*.sol' 'abi\.encodeWithSignature|abi\.encodeWithSelector|bytes4\s+selector'
rg -n --glob '*.sol' 'function\s+(execute|multicall|batch|aggregate|onMessage|handleMessage|_executeCrossChainTx|performAction)\s*\('
rg -n --glob '*.sol' 'msg\.sender\s*==\s*address\(this\)'
rg -n --glob '*.sol' 'assembly\s*\{[^}]*delegatecall'
rg -n --glob '*.sol' 'selfdestruct|suicide\('
```

## Invariants to break

1. `assert(owner() == expectedOwner)` after an attacker drives every `execute/multicall` path with `target = address(this)` and `data = abi.encodeWithSignature("transferOwnership(address)", attacker)`.
2. `assert(tokenAllowance(router, attacker) == 0)` — a router's standing approvals must not be spendable by calling `router.execute(token, transferFrom(...))`.
3. `assert(keepers.length == 1 && keepers[0] == expectedKeeper)` after an attacker submits a cross-chain message whose `_method` targets the keeper-management selector.
4. `assert(implementationSlot == expected)` after arbitrary calldata through the proxy.
5. `assert(address(target).code.length > 0)` before any delegatecall (no delegatecall to an EOA/empty address, which "succeeds" and silently wipes state expectations).

## Attack recipe

1. Enumerate every `delegatecall` site and classify `target`/`data` provenance. Keep only sites where either is derived from calldata, a public mapping, or a message payload.
2. For a generic executor: craft `data = abi.encodeWithSelector(SomePrivilegedFn.selector, attacker)`; target = `address(this)` (the executor's own storage is what matters) — `transferOwnership`, `setImplementation`, `addKeeper`, `approve`.
3. For a cross-chain manager: build the message so the inner call selector is the privileged setter (`putCurEpochConPubKeyBytes`, `setTrustedRemote`), then have the handler execute it against its own `dataContract` — the handler is the owner of the store, so no signature is needed.
4. For an aggregator with standing approvals: call `router.swap(token, 0, abi.encodeWithSelector(ERC20.transferFrom.selector, router, attacker, amount))` — `target = token`, `data = transferFrom(router, attacker, router.balanceOf)`.
5. Optionally chain with `selfdestruct` when the target's bytecode is replaced on a later `CREATE2`.
6. Withdraw in the same transaction (or immediately: the state change is permanent).

## False positives

- Target is a `constant`/`immutable` address set in the constructor and data is `abi.encodeWithSelector(Fixed.selector, ...)` — the callee is fixed, no injection.
- `delegatecall` inside a library function that is only reachable from `internal` code paths with compile-time-known selectors.
- The pattern is a proxy whose `implementation` is `onlyOwner`/`onlyAdmin` and additionally behind a timelock.
- `execute` is gated by `require(target == whitelistedTarget && selector == whitelistedSelector)` for both.
- `delegatecall` in test/mock files or in `console` helpers.

## Confirmed examples

1. **Poly Network, 2021-08-10** (Ethereum/BSC/Polygon, $611M). `EthCrossChainManager.verifyHeaderAndExecuteTx` executed a cross-chain message by building calldata from an attacker-supplied `_method` string and `_args`, and calling `_toContract` with it. The manager called `EthCrossChainData.putCurEpochConPubKeyBytes`, and since the manager *is* that contract's `owner`, the `msg.sender == owner` guard passed: the call rewrote the keeper public-key list. The attacker then produced valid messages as the new keeper. The injection point is the attacker-chosen selector executed with privileged-caller identity (same family as a delegatecall injection; the primitive was a manager-mediated call, not a raw `delegatecall`). https://rekt.news/polynetwork-rekt
2. **Parity multisig, 2017-07-19** (Ethereum, ~153k ETH): wallets were `delegatecall` proxies whose `target` (the library) was shared and had an unprotected `initWallet`, turning the delegatecall surface into universal ownership. https://blog.openzeppelin.com/on-the-parity-wallet-multisig-hack-405a8c12e8f7
3. **SWC-112 – Delegatecall to Untrusted Callee** (registry): canonical description of the injection shape, with the `msg.sender == address(this)` mitigation and its multicall bypass. https://swcregistry.io/docs/SWC-112
