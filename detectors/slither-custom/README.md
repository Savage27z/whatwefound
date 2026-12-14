# Slither detector pack (8 detectors)

Installable Slither plugin: `pip install -e .` registers the `slither_analyzer.plugin`
entry point `dd`, so every detector is reachable as `slither --detect dd-<name>`.

Layout: `src/dd_plugin/detectors/*.py` (one detector per class), `src/dd_plugin/util.py`
(SlithIR helpers: auth-guard detection, storage-write resolution through reference
variables, taint propagation), `examples/<class>/{Vulnerable,Safe}.sol`, `tests/`.

Reproduce everything:

```bash
python3 -m venv .venv && . .venv/bin/activate
pip install slither-analyzer solc-select pytest && solc-select install 0.8.24 && solc-select use 0.8.24
pip install -e slither/
./slither/run_detectors.sh      # writes slither/runs/*.log + summary
pytest slither/tests -q          # 17 tests, all passing
```

## `dd-missing-access-control` — Missing access control on a privileged store

Fires when an external/public non-view function writes a storage variable whose name matches a privilege/economics vocabulary (owner, admin, fee, oracle, impl, paus, treasury, rate, price, ...) and no authentication modifier or caller check guards the write.

* vulnerable example: `examples/missing_access_control/Vulnerable.sol` — Vault owner, fee recipient, pause switch and oracle pointer are all writable by anyone.
* safe example: `examples/missing_access_control/Safe.sol` — Every setter is behind `onlyOwner`.
* test: `tests/test_detectors.py` (`test_fires_on_vulnerable`, `test_silent_on_safe`)

```console
$ slither --detect dd-missing-access-control examples/missing_access_control/Vulnerable.sol
INFO:Detectors:
Detector: dd-missing-access-control
VaultFeeRed.setFeeRecipient(address) (examples/missing_access_control/Vulnerable.sol#19-21) is externally callable and writes privileged slot `feeRecipient` with no caller authentication: feeRecipient = recipient (examples/missing_access_control/Vulnerable.sol#20)
VaultFeeRed.setFeeBps(uint256) (examples/missing_access_control/Vulnerable.sol#23-25) is externally callable and writes privileged slot `feeBps` with no caller authentication: feeBps = bps (examples/missing_access_control/Vulnerable.sol#24)
VaultFeeRed.setPaused(bool) (examples/missing_access_control/Vulnerable.sol#27-29) is externally callable and writes privileged slot `paused` with no caller authentication: paused = p (examples/missing_access_control/Vulnerable.sol#28)
Reference: https://github.com/crytic/slither/wiki/Detector-Documentation
INFO:Slither:examples/missing_access_control/Vulnerable.sol analyzed (1 contracts with 1 detectors), 3 result(s) found

$ slither --detect dd-missing-access-control examples/missing_access_control/Safe.sol
INFO:Slither:examples/missing_access_control/Safe.sol analyzed (1 contracts with 1 detectors), 0 result(s) found
```

Known blind spots:

* User-accounting setters (`deposit`, `withdraw`) keyed on `msg.sender` are deliberately not reported — that is the scoping that keeps precision usable, and also its main blind spot.
* A guard implemented inside an internal helper called before the write is only recognised if the condition sits in the same function.

## `dd-unchecked-transfer` — Unchecked external call return value

Fires when the IR lvalue of a `transfer`/`transferFrom`/`approve` call, or the success flag of a low-level `call`/`send`, is never read by any later operation in the function.

* vulnerable example: `examples/unchecked_transfer/Vulnerable.sol` — `token.transfer(msg.sender, amount)` is executed as a statement after the balance is debited.
* safe example: `examples/unchecked_transfer/Safe.sol` — `require(token.transfer(...), "failed")`.
* test: `tests/test_detectors.py` (`test_fires_on_vulnerable`, `test_silent_on_safe`)

```console
$ slither --detect dd-unchecked-transfer examples/unchecked_transfer/Vulnerable.sol
INFO:Detectors:
Detector: dd-unchecked-transfer
PayoutRed.withdraw(uint256) (examples/unchecked_transfer/Vulnerable.sol#23-27) discards the ERC20 `transfer` return value of this call: token.transfer(msg.sender,amount) (examples/unchecked_transfer/Vulnerable.sol#26)
Reference: https://github.com/crytic/slither/wiki/Detector-Documentation
INFO:Slither:examples/unchecked_transfer/Vulnerable.sol analyzed (2 contracts with 1 detectors), 1 result(s) found

$ slither --detect dd-unchecked-transfer examples/unchecked_transfer/Safe.sol
INFO:Slither:examples/unchecked_transfer/Safe.sol analyzed (2 contracts with 1 detectors), 0 result(s) found
```

Known blind spots:

* Uses SlithIR use-def rather than source text, so `(bool ok,) = ...` handled afterwards is not a false positive.
* Reverting-style tokens (USDC) can never trigger this exploit; the detector does not know token semantics and reports the pattern regardless.

## `dd-delegatecall-injection` — Delegatecall to a caller-controlled target

Fires on a `delegatecall` whose destination is in the taint closure of function parameters, `msg.data`, or a storage slot that an unauthenticated entry point can rewrite.

* vulnerable example: `examples/delegatecall_injection/Vulnerable.sol` — `function execute(address target, bytes data)` delegatecalls straight into `target`.
* safe example: `examples/delegatecall_injection/Safe.sol` — The target lives in storage written only by `onlyOwner`, and `execute` is owner-gated.
* test: `tests/test_detectors.py` (`test_fires_on_vulnerable`, `test_silent_on_safe`)

```console
$ slither --detect dd-delegatecall-injection examples/delegatecall_injection/Vulnerable.sol
INFO:Detectors:
Detector: dd-delegatecall-injection
ProxyRed.execute(address,bytes) (examples/delegatecall_injection/Vulnerable.sol#14-18) performs `delegatecall` into a caller-controlled target `target`: (ok,ret) = target.delegatecall(data) (examples/delegatecall_injection/Vulnerable.sol#15)
Reference: https://github.com/crytic/slither/wiki/Detector-Documentation
INFO:Slither:examples/delegatecall_injection/Vulnerable.sol analyzed (1 contracts with 1 detectors), 1 result(s) found

$ slither --detect dd-delegatecall-injection examples/delegatecall_injection/Safe.sol
INFO:Slither:examples/delegatecall_injection/Safe.sol analyzed (1 contracts with 1 detectors), 0 result(s) found
```

Known blind spots:

* Taint is flow-sensitive within a function and only one hop across storage; a target laundered through an assembly block or an event-driven setter is missed.
* An owner-only setter is treated as trusted. If that owner is itself weak, this detector says nothing.

## `dd-tx-origin-auth` — tx.origin used as an authorization primitive

Fires when `tx.origin` appears in a `require`/`if` condition (without `msg.sender` in the same condition) that gates a storage write or an external call.

* vulnerable example: `examples/tx_origin_auth/Vulnerable.sol` — `require(tx.origin == owner)` before the sweep.
* safe example: `examples/tx_origin_auth/Safe.sol` — `if (msg.sender != owner) revert NotOwner();`.
* test: `tests/test_detectors.py` (`test_fires_on_vulnerable`, `test_silent_on_safe`)

```console
$ slither --detect dd-tx-origin-auth examples/tx_origin_auth/Vulnerable.sol
INFO:Detectors:
Detector: dd-tx-origin-auth
WalletRed.sweep(address) (examples/tx_origin_auth/Vulnerable.sol#13-19) authorizes with `tx.origin` and that check gates a state or value change: require(bool,string)(tx.origin == owner,not owner) (examples/tx_origin_auth/Vulnerable.sol#14)
Reference: https://github.com/crytic/slither/wiki/Detector-Documentation
INFO:Slither:examples/tx_origin_auth/Vulnerable.sol analyzed (1 contracts with 1 detectors), 1 result(s) found

$ slither --detect dd-tx-origin-auth examples/tx_origin_auth/Safe.sol
INFO:Slither:examples/tx_origin_auth/Safe.sol analyzed (1 contracts with 1 detectors), 0 result(s) found
```

Known blind spots:

* Requires the condition to gate a state or value change, which suppresses the informational hits the built-in `tx-origin` detector reports on pure views.
* A `tx.origin` check that guards nothing (logging only) is not reported.

## `dd-unprotected-initializer` — Unprotected initializer

Fires when a function named `init*`/`initialize*` is externally callable, writes storage, and has no `initializer`-style modifier, no re-init flag read, and no caller check.

* vulnerable example: `examples/unprotected_initializer/Vulnerable.sol` — `function initialize(address o) external { owner = o; }`.
* safe example: `examples/unprotected_initializer/Safe.sol` — `require(!initialized, ...)` plus a constructor that locks the implementation.
* test: `tests/test_detectors.py` (`test_fires_on_vulnerable`, `test_silent_on_safe`)

```console
$ slither --detect dd-unprotected-initializer examples/unprotected_initializer/Vulnerable.sol
INFO:Detectors:
Detector: dd-unprotected-initializer
VaultInitRed.initialize(address) (examples/unprotected_initializer/Vulnerable.sol#11-14) is an unguarded initializer: no `initializer` modifier, no re-init flag and no caller check before its privileged writes.
Reference: https://github.com/crytic/slither/wiki/Detector-Documentation
INFO:Slither:examples/unprotected_initializer/Vulnerable.sol analyzed (1 contracts with 1 detectors), 1 result(s) found

$ slither --detect dd-unprotected-initializer examples/unprotected_initializer/Safe.sol
INFO:Slither:examples/unprotected_initializer/Safe.sol analyzed (1 contracts with 1 detectors), 0 result(s) found
```

Known blind spots:

* Recognises the OpenZeppelin `initializer`/`reinitializer` modifiers and custom `initialized` flags by name.
* An initializer protected by a `deployer`-only check is accepted as safe even when the deployer key is hot.

## `dd-missing-slippage` — Swap without a caller-supplied output bound

Fires when an entry point calls a swap-like function (`swap*`, `exactInput*`, `addLiquidity*`, `exchange*`) and none of its own parameters carries an output bound (`min`, `slippage`, `limit`, `amountOutMin`).

* vulnerable example: `examples/missing_slippage/Vulnerable.sol` — `ROUTER.swapExactTokensForTokens(amountIn, 0, path, msg.sender, block.timestamp)`.
* safe example: `examples/missing_slippage/Safe.sol` — `zapIn(amountIn, minOut, path, deadline)` forwards the caller's bound.
* test: `tests/test_detectors.py` (`test_fires_on_vulnerable`, `test_silent_on_safe`)

```console
$ slither --detect dd-missing-slippage examples/missing_slippage/Vulnerable.sol
INFO:Detectors:
Detector: dd-missing-slippage
ZapRed.zapIn(uint256,address[]) (examples/missing_slippage/Vulnerable.sol#29-33) performs `swapExactTokensForTokens` with no caller-controlled minimum output; the bound is fixed inside the callee or zero: ROUTER.swapExactTokensForTokens(amountIn,0,path,msg.sender,block.timestamp) (examples/missing_slippage/Vulnerable.sol#32)
Reference: https://github.com/crytic/slither/wiki/Detector-Documentation
INFO:Slither:examples/missing_slippage/Vulnerable.sol analyzed (3 contracts with 1 detectors), 1 result(s) found

$ slither --detect dd-missing-slippage examples/missing_slippage/Safe.sol
INFO:Slither:examples/missing_slippage/Safe.sol analyzed (3 contracts with 1 detectors), 0 result(s) found
```

Known blind spots:

* Name-based: a parameter called `protection` that is really the min-out is missed, and a param called `minSomething` that is ignored passes.
* Only sees the direct callee; a swap two internal hops down is missed.

## `dd-unsafe-approve` — Unsafe approve pattern

Fires when `approve` grants `type(uint256).max` (resolved through assignments/type conversions) to a spender derived from caller input, or leaves an unlimited allowance with no `approve(spender, 0)` reset in the same function.

* vulnerable example: `examples/unsafe_approve/Vulnerable.sol` — `token.approve(spender, type(uint256).max)` where `spender` is a parameter.
* safe example: `examples/unsafe_approve/Safe.sol` — Allowance is zeroed first and only a bounded amount is approved.
* test: `tests/test_detectors.py` (`test_fires_on_vulnerable`, `test_silent_on_safe`)

```console
$ slither --detect dd-unsafe-approve examples/unsafe_approve/Vulnerable.sol
INFO:Detectors:
Detector: dd-unsafe-approve
ApproverRed.approveFor(address) (examples/unsafe_approve/Vulnerable.sol#17-19): an unlimited allowance is granted to a spender the caller controls: token.approve(spender,type()(uint256).max) (examples/unsafe_approve/Vulnerable.sol#18)
Reference: https://github.com/crytic/slither/wiki/Detector-Documentation
INFO:Slither:examples/unsafe_approve/Vulnerable.sol analyzed (2 contracts with 1 detectors), 1 result(s) found

$ slither --detect dd-unsafe-approve examples/unsafe_approve/Safe.sol
INFO:Slither:examples/unsafe_approve/Safe.sol analyzed (2 contracts with 1 detectors), 0 result(s) found
```

Known blind spots:

* Exact-amount approvals are never reported even when the spender is untrusted — the detector is about unlimited standing exposure, not spender trust in general.
* `increaseAllowance`/`forceApprove` helpers are not modelled.

## `dd-reentrancy-no-cei` — Reentrancy: storage written after an external call

Fires when, inside one entry point without a reentrancy guard, an external call (`call`/`send`/`transfer`/ERC20 call) is followed by a write to a state variable.

* vulnerable example: `examples/reentrancy_no_cei/Vulnerable.sol` — Pay the caller with `call{value:}` then `balances[msg.sender] = 0`.
* safe example: `examples/reentrancy_no_cei/Safe.sol` — `nonReentrant` plus the debit before the call.
* test: `tests/test_detectors.py` (`test_fires_on_vulnerable`, `test_silent_on_safe`)

```console
$ slither --detect dd-reentrancy-no-cei examples/reentrancy_no_cei/Vulnerable.sol
INFO:Detectors:
Detector: dd-reentrancy-no-cei
BankRed.withdraw() (examples/reentrancy_no_cei/Vulnerable.sol#12-18) writes `balances` after an external call and has no reentrancy guard: balances[msg.sender] = 0 (examples/reentrancy_no_cei/Vulnerable.sol#17)
Reference: https://github.com/crytic/slither/wiki/Detector-Documentation
INFO:Slither:examples/reentrancy_no_cei/Vulnerable.sol analyzed (1 contracts with 1 detectors), 1 result(s) found

$ slither --detect dd-reentrancy-no-cei examples/reentrancy_no_cei/Safe.sol
INFO:Slither:examples/reentrancy_no_cei/Safe.sol analyzed (1 contracts with 1 detectors), 0 result(s) found
```

Known blind spots:

* Order-only: it cannot tell whether the written slot is the one that authorised the call, so it over-reports on functions that legitimately write unrelated state after a call (`emit`-adjacent bookkeeping, caches).
* Cross-function and read-only reentrancy are out of scope for this detector.
