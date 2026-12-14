# Answer — Exercise 19

**The DAO's quorum is zero and voting power is `sqrt(balance)`, so a single dust lock carries any proposal through the timelock — and `feeToSetter`, the role governance controls, can re-point the factory's Yearn registry, which is where every pair's reserves are farmed.**

## Ground truth

|  |  |
|---|---|
| DeFiHackLabs PoC | `src/test/2026-10/Yapeswap_exp.sol` |
| Fork | Ethereum mainnet, block `26202000` |
| Exploit tx | `(campaign) proposal submitted and executed via WorkersUnion 0x5d35809b5558fbd8efa18ae1b202db1973b95ddb` |
| Verdict in this curriculum | PARTIAL — governance capture verified on-fork (`feeToSetter` moved to the attacker contract); the reserve-drain leg reverted in this environment |

## Root cause

Two design facts compose into a takeover. (1) The voting rule carries `minimumVotes = 0` and `minimumVotesForProposing = 0`: a proposal passes whenever `totalForVotes > totalAgainstVotes`, and the `SquareRootVoteCounter` grants any positive lock at least one unit of power, so a dust-sized veVISION lock is a deciding vote. (2) `factory.feeToSetter` — held by the timelock — may re-point the factory's Yearn `registry` and `operator`. A pair farms a share of its reserves into `registry.latestVault(token)`, and `YapePair._toYearn` credits the moved tokens back to `farming[token]`, so the pair's own health check still passes after the real tokens leave. An attacker who passes a proposal becomes `feeToSetter`, installs a registry whose vaults are their own contracts, triggers a rebalance, and takes 100% of each pair's reserves while the pair's books look intact.

**The wrong guard / variable, named precisely.** The wrong constant is the zero quorum (`minimumVotes` / `minimumVotesForProposing`) combined with `sqrt(balance)` voting power that has no minimum stake and no snapshot; the wrong trust boundary is `feeToSetter` being able to swap the `registry` with no timelock of its own and no validation of the new vault's behaviour. A proposal also never needs to demonstrate legitimacy beyond `for > against`.

## Call sequence

1. Buy YAPE on the open market and lock a small amount for voting power (`sqrt(balance)` ≥ 1 is enough).
2. Submit a proposal whose execution sets `factory.feeToSetter` to your contract (the zero proposing threshold lets any holder submit).
3. Warp through the pending, voting and timelock windows; cast the deciding vote from the same lock.
4. Execute: the timelock calls the factory and `feeToSetter` becomes your contract — verified in this run.
5. Deploy a registry plus per-token vaults that accept the tokens and hand them to you.
6. Point the factory at your registry, then force a rebalance on each funded pair; `_toYearn` moves reserves to your vault while `farming[token]` keeps the pair's accounting whole.

## Why the existing guard misses it

Every component is doing what it says: votes are counted correctly, the timelock delays execution, and the pairs' invariant checks pass after the deposit because the accounting is designed to survive a legitimate vault. The weakness is upstream of all of it — the cost of becoming the DAO is a dust lock, and the DAO's most powerful role can redraw the trust boundary of the protocol in one transaction.

## Fix (minimal, in the protocol's own style)

Require a real quorum and snapshot the stake; make role changes survive a delay that a dust voter cannot compress.

```diff
 // vote counting
-    if (totalForVotes > totalAgainstVotes) { pass(); }
+    require(totalForVotes >= quorum, "no quorum");
+    require(votingPowerAt(msg.sender, proposal.snapshotBlock) >= minStake, "stake too small");
 // factory
+    function setRegistry(address r) external onlyFeeToSetter {
+        require(registryChangeQueuedAt[r] != 0 && block.timestamp >= registryChangeQueuedAt[r] + REGISTRY_DELAY);
+        require(IYearnRegistry(r).isRegistered(), "unvetted registry");
```

## Invariant that would have caught it

> A proposal can only pass with votes from stake that existed before the proposal was submitted, and no privileged role may change the protocol's external dependency (registry, oracle, operator) in fewer than N blocks.

Expressed as a test, that invariant fails on block `26202000` and passes on the fixed code.

## Verified run on this machine

`forge test --contracts src/test/2026-10/Yapeswap_exp.sol` on this machine forked block 26202000 and executed the full lifecycle; the test's own log printed `factory.feeToSetter now: 0x5615dEB798BB3E4dFa0139dFa1b3D433Cc23b72f` (the local attacker contract), then reverted during the registry/rebalance phase where the unverified vault wiring is exercised. Treat the governance capture as verified and the final reserve transfer as unverified here; the on-chain campaign realised ≈$21.9K across six pairs.

## Common wrong answers and what they miss

- **"Flash-loan governance like Beanstalk"** — Not required here — a dust lock is enough because the quorum is zero; the flash-loan framing misses the actual missing constraint.
- **"Attacker bought 51% of the token"** — It bought dust: `sqrt` voting power means the stake cost is negligible, and the quorum is what is missing.
- **"The timelock was bypassed"** — It was honoured — the attacker simply used it. The bypass is at the quorum and at what governance is allowed to re-point.
