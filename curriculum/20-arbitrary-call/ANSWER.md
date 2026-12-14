# Answer — Exercise 20

**The route's pool address is unvalidated, so the router calls `swap()` on the attacker's own contract, which re-enters the router's public swap callback with attacker-chosen `(token, payer)` — and the callback pulls the token from the payer.**

## Ground truth

|  |  |
|---|---|
| DeFiHackLabs PoC | `src/test/2023-04/Sushi_Router_exp.sol` |
| Fork | Ethereum mainnet, block `17007841` |
| Exploit tx | `0x04b166e7b4ab5105a8e9c85f08f6346de1c66368687215b0e0b58d6e5002bc32` |
| Verdict in this curriculum | PASS |

## Root cause

`processRoute` decodes a route the caller supplies and, for a `command` byte, calls `pool.swap(recipient, zeroForOne, amountSpecified, limit, data)` on whatever address the route names as `pool`. Nothing validates that this address is a real pool. The attacker names its own contract, whose `swap()` re-enters the router's `uniswapV3SwapCallback(100e18, 0, abi.encode(WETH, victim))`; that callback decodes `data` as `(token, payer)` and executes `token.transferFrom(payer, ...)` — draining the victim's standing allowance. The route's trailing 20 bytes (the recipient) can also be replaced, so the proceeds are routed to the attacker.

**The wrong guard / variable, named precisely.** The wrong input is the route's `pool` field, which is used as a call target with no whitelist or type check (`pool.code.length > 0` is not enough); the wrong trust inside the callback is `payer` — a caller-supplied field that should be constrained to `msg.sender` (or to the router's own recorded payer for this swap).

## Call sequence

1. Build a route with `commandCode = 1`, `pool = <attacker contract>`, `zeroForOne = 0`, recipient = anything.
2. Call `processor.processRoute(native, 0, native, 0, address(0), route)`.
3. The processor calls `attacker.swap(recipient, false, amountSpecified, limit, data)`.
4. The attacker's `swap()` calls `processor.uniswapV3SwapCallback(100e18, 0, abi.encode(WETH, victimAddress))`.
5. The callback decodes WETH and the victim as `(token, payer)` and calls `WETH.transferFrom(victim, processor, 100e18)` — the victim's standing approval makes it succeed.
6. The processor settles and forwards the WETH to the attacker.

## Why the existing guard misses it

The router is a faithful executor: it does exactly what the route says, and it does exactly what the callback payload says. Both of those are attacker-controlled inputs. There is no check that the target is a pool, and no check that the payer is the caller, so a legitimate 'pull my tokens in' primitive becomes 'pull anyone's tokens'.

## Fix (minimal, in the protocol's own style)

Validate the pool against a known registry and bind the callback's payer to the caller.

```diff
 function processRouteInternal(...) private returns (uint256) {
     ...
-    (bool success, bytes memory result) = pool.call(abi.encodeWithSelector(IPool.swap.selector, ...));
+    require(factory.isPool[pool], "unknown pool");
+    require(recipient == msg.sender, "recipient must be caller");
+    (bool success, bytes memory result) = pool.call(...);
 }
 function uniswapV3SwapCallback(int256 a0, int256 a1, bytes calldata data) external {
     (address token, address payer) = abi.decode(data, (address, address));
+    require(payer == msg.sender || payer == address(this), "payer must be caller");
     IERC20(token).transferFrom(payer, msg.sender, uint256(a0 > 0 ? a0 : a1));
```

## Invariant that would have caught it

> For any `processRoute` call, the only addresses whose token balances decrease are the caller and pools registered by the router's factory; and the router never calls an address that is not a registered pool.

Expressed as a test, that invariant fails on block `17007841` and passes on the fixed code.

## Verified run on this machine

`forge test --contracts src/test/2023-04/Sushi_Router_exp.sol` on this machine: `[PASS] testExp()` with `WETH balance before attack: 0` → `WETH balance after attack: 100000000000000000000` (100 WETH from the victim's standing approval).

## Common wrong answers and what they miss

- **"The victim approved a malicious contract"** — The approval is to the legitimate router; the attacker abuses the router's own callback.
- **"Reentrancy into the processor"** — The reentry is the mechanism, not the cause: without the unvalidated `pool` and `payer` fields, no reentry is possible.
- **"Unchecked low-level call return value"** — The call succeeds; the problem is what it is allowed to call and with which payer.
