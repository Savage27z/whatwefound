# Answer — Exercise 18

**`verifyReport(bytes)` verifies the DON signature but never compares the report's timestamp with the stored one, so anyone can replay an old, validly-signed report to overwrite the live price — then borrow against the over-valued collateral.**

## Ground truth

|  |  |
|---|---|
| DeFiHackLabs PoC | `src/test/2026-09/PrimeFinance_exp.sol` |
| Fork | HyperEVM (Hyperliquid EVM), block `46060986` |
| Exploit tx | `0xff990876d863a61732779c341991215856c89420b84daaf31eece7ecd5ff4243` |
| Verdict in this curriculum | PASS |

## Root cause

`DataStreamConsumer.verifyReport(bytes)` forwards the report to the Chainlink Verifier proxy, which performs the real DON threshold-signature check (six `ecrecover`s on the `0x01` precompile) and returns the decoded price; the consumer then writes it into storage for that feed. The function never checks that the report's round or timestamp is newer than the currently stored observation, and it is not restricted to a forwarder. Replaying the attacker's captured reports pushes the PRFI feed to ~$0.1101 against a real price near $0.0021 — a ~52× inflation — after which the attacker flash-borrows 100 WHYPE, buys 795,587 PRFI on the thin pool, supplies it as collateral, and borrows 425.52 WHYPE against it.

**The wrong guard / variable, named precisely.** The wrong check is the absent `require(report.timestamp > latest[feed].timestamp)` (and the absent staleness bound `block.timestamp - report.timestamp <= MAX_STALENESS`) inside `verifyReport`; the wrong trust assumption is that a valid signature implies a current observation. The secondary missing piece is caller restriction: the consumer has no `onlyForwarder` guard.

## Call sequence

1. Recover two DON-signed report payloads from the exploit trace (they are historical observations for PRFI and WHYPE).
2. Call `verifyReport(report)` from your own contract: the signature check passes, and the stale price is written over the live one.
3. Flash-borrow 100 WHYPE from Morpho Blue.
4. Buy 795,587 PRFI with 26.82 WHYPE on the thin WHYPE/PRFI pair.
5. Supply the PRFI as collateral to the lending pool, now valued at ~52× its real price, and borrow 425.52 WHYPE against it.
6. Repay the flash loan and keep ~397 WHYPE.

## Why the existing guard misses it

The consumer is doing a real, correct cryptographic verification, and the report it accepts is genuinely signed by the DON. What it never establishes is *when* that observation was true. A signed price is an assertion about a moment; without a monotonicity check, the strongest signature in the world authenticates a fact that is no longer true.

## Fix (minimal, in the protocol's own style)

Enforce monotonic timestamps and a staleness window, and restrict who may push reports.

```diff
 function verifyReport(bytes calldata payload) external {
     (bytes32 feedId, uint64 ts, int192 price) = _verifyAndDecode(payload);
+    Observation memory last = latest[feedId];
+    require(ts > last.timestamp, "stale report");
+    require(block.timestamp - ts <= MAX_STALENESS, "report too old");
+    require(msg.sender == forwarder, "unauthorised sender");
     latest[feedId] = Observation(ts, price);
 }
```

## Invariant that would have caught it

> `latest[feed].timestamp` is strictly increasing over all accepted reports, and every price consumed by the lending market satisfies `block.timestamp - timestamp <= MAX_STALENESS`.

Expressed as a test, that invariant fails on block `46060986` and passes on the fixed code.

## Verified run on this machine

`forge test --contracts src/test/2026-09/PrimeFinance_exp.sol` on this machine (archival HyperEVM endpoint, fork 46060986): `[PASS] testExploit()` with `WHYPE drained from reserve: 425.521620381705945356`, `WHYPE net profit to attacker: 397.021620381705945356`.

## Common wrong answers and what they miss

- **"Forged a Chainlink signature"** — No signature is forged; the reports are validly signed historical observations.
- **"Price manipulation of the WHYPE/PRFI pool"** — The pool buy is only how the attacker converts borrowed value; the leverage comes from the feed.
- **"The oracle is centralised, therefore attackable"** — The oracle is decentralised and correct as a signature scheme; the consumer's freshness logic is what is missing.
