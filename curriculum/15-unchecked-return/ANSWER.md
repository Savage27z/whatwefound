# Answer — Exercise 15

**The module calls `source._releaseFromFundsModule(...)` and credits whatever number comes back, without checking that its own balance rose by that number — so a source you write can report the module's entire balance while sending nothing, and the payout branch then pays it out of pooled user funds.**

## Ground truth

|  |  |
|---|---|
| DeFiHackLabs PoC | `src/test/2026-10/SliceFundsModule_exp.sol` |
| Fork | Base, block `52866121` |
| Exploit tx | `0x02b039a6345348d984e4a0b70dd233127772206e61ce82c390c4709c0b8d790a` |
| Verdict in this curriculum | PASS |

## Root cause

The entry point iterates a caller-supplied `sources` array; for each source it calls `_releaseFromFundsModule(recipient, token)` and credits the recipient a `Deposit` of exactly the returned amount, with no comparison against the module's balance delta. When the boolean is true it also pays that credited amount out of the module's pooled reserves. The source list is never checked against an owner-registered set, so an attacker can pass a contract that returns a non-zero number while transferring nothing.

**The wrong guard / variable, named precisely.** The missing check is `require(balanceAfter - balanceBefore == reported, "unbacked credit")` around the external call. The wrong input is the callee's **return value** used as the deposit amount; the caller-supplied `sources` array is the second wrong trust decision (no allowlist).

## Call sequence

1. Phase 1 (pooling): call the entry point with `payout = false` and the real product contracts as sources and the real investors as recipients, so genuine user funds move into the module.
2. Deploy `FakeSource` whose `_releaseFromFundsModule` returns `address(module).balance` (or the module's USDC balance) and transfers nothing.
3. Phase 2 (draining): call the entry point with `payout = true`, sources = [FakeSource], recipient = attacker, token = ETH or USDC.
4. The module credits the attacker with the reported amount and immediately pays it out from the pooled reserve.

## Why the existing guard misses it

The module is doing the right thing with the number it is given: it accounts for the deposit, it pays out the deposit, and the arithmetic is exact. The trust boundary is wrong in two places at once — who may be a source, and whether the reported number corresponds to tokens that arrived.

## Fix (minimal, in the protocol's own style)

Measure the balance delta and pay out only what arrived; restrict the source set.

```diff
 for (uint256 i; i < sources.length; ++i) {
-    uint256 amount = ISource(sources[i])._releaseFromFundsModule(recipient, token);
-    deposits[recipient][token] += amount;
+    uint256 before = _balance(token, address(this));
+    uint256 reported = ISource(sources[i])._releaseFromFundsModule(recipient, token);
+    uint256 received = _balance(token, address(this)) - before;
+    require(received == reported, "unbacked credit");
+    deposits[recipient][token] += received;
+    require(registeredSource[sources[i]], "unknown source");
```

## Invariant that would have caught it

> `sum of all deposits[token] <= module balance[token]` at the end of every transaction, and every credit is equal to an observed `balanceOf` increase in the same call.

Expressed as a test, that invariant fails on block `52866121` and passes on the fixed code.

## Verified run on this machine

`forge test --contracts src/test/2026-10/SliceFundsModule_exp.sol --evm-version cancun` on this machine: `[PASS] testExploit()` with `ETH drained (wei): 8716935563284127413` and `USDC drained (unit): 19820734001`.

## Common wrong answers and what they miss

- **"Reentrancy via the callback"** — The callback is expected; the bug survives any reentrancy guard because the reported number is simply believed.
- **"The proxy was upgradeable by anyone"** — The drain uses the module's normal, permissionless business entry point.
- **"Attacker passed a malicious token"** — The token is the real ETH/USDC; only the source is attacker-controlled.
