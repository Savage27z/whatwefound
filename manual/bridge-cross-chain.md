# Bridge / Cross-chain

Covers lock-and-mint, burn-and-release, liquidity-network bridges, light-client bridges
(IBC/Gnosis-AMB style), optimistic bridges with fraud proofs, and the verifier contracts that
authorise them. The defining property: **the destination chain spends value the source chain
merely promised**, so authorisation is a signature/proof check on user-supplied bytes. Every
bridge critical is a successful forgery of that check.

## Threat model

| Actor | Capital | Txs | Goal |
|---|---|---|---|
| Message forger | gas (+ one valid message to copy) | 1 | Make the verifier accept a proof/message that no source-chain event produced |
| Replayer | one captured relayer message | 2 | Submit the same valid message twice (destination has no consumed set, or the id excludes a field) |
| Validator attacker | 5-of-9 key compromise, or 1 hot key | 1 | Sign a fraudulent withdrawal with a real quorum |
| Light-client attester | RPC access | 1 | Feed the relayer a header chain that never happened (unfinalised fork) and withdraw on the minority fork |
| Calldata smuggler | gas | 1 | Pass a valid message whose *destination calldata* targets the bridge's own admin/upgrade function |
| Liquidity-crunch trader | n/a | 1 | Drain the destination pool by bridging in during a pause/halt on the source |

The single most useful severity line: **"who is the trusted party and how many of them must
collude"**. A bridge with a 2-of-5 multisig is not "exploitable" — it is "trusted by 2 people",
which is a *design* statement, not a bug, unless the multisig can be changed without the
timelock the docs promise.

Sources: https://github.com/transmissions11/solcurity ; https://secureum.substack.com/

## Asset flow map

```
source chain                                  destination chain
user --lock--> bridge vault (or burn)          verifier <-- proof/message/attestations
                    |                                |
                    | emits MessageSent(id,...)      | (1) verify proof against trusted root/guardians
                    v                                v  (2) mark id consumed
                relayer/validator set ---------->  (3) execute/deliver calldata
                                                     |
                                                     v
                                             minted wrapped asset (or unlocked vault)
```

Four distinct authorisation surfaces — audit them separately, because a finding in one is
not mitigated by the others:
1. **The proof system** (merkle/IAVL/zk/light-client): does verification actually recompute
   the leaf hash from the message and walk to the trusted root?
2. **The trusted root / guardian set**: where does it come from, is `0x0` a valid value, and
   can the set change without quorum?
3. **The replay guard**: is `consumed[messageId]` written *before* the external call, and does
   `messageId` include every field that changes the effect (chain ids, recipient, amount,
   nonce, target contract)?
4. **The execution target**: is there an allowlist of (contract, selector), or does the bridge
   call arbitrary `(address, bytes)` on behalf of the user?

## The 12 questions that find most criticals here

1. **What exactly is hashed into the message id?** Write it out:
   `keccak(chainIdFrom, chainIdTo, nonce, sender, target, value, payload, gasLimit)`. Any
   omitted field is an exploitable ambiguity — a message for chain A replayed on chain B, or a
   payload mutated while the id stays constant.
2. **Is `consumed`/`executed` set before the external call?** If after, a reentrant receiver
   executes twice (see `reentrancy.cei-violation`). Also check the id is deleted/marked in the
   same mapping the verifier reads — two mappings = one gap.
3. **Is a zero/uninitialised root or guardian set treated as valid?** Nomad's entire $190M
   loss. Grep for `mapping(bytes32 => bool) acceptableRoot`, `root == bytes32(0)`,
   `initialize` writing an empty-array merkle root, and `guardianSet.length == 0`.
4. **Does the proof verifier recompute the leaf from the value, or trust the nodes it is
   given?** For merkle/IAVL: the leaf hash must be `H(key || value)` with a length-prefixed
   encoding, and the path must be keyed. A verifier that only checks "the given sibling hashes
   fold into the root" accepts an arbitrary `(key, value)` if the attacker controls siblings.
   BNB Bridge 2022 is this class.
5. **Does the Solana verifier read the instruction from the real sysvar account?** Check
   `sysvar_instructions::id()` equality, `load_instruction_at` bounds, and that the
   `secp256k1` instruction is at the expected index. If not, the attacker supplies their own
   "verified instruction" account (Wormhole 2022, `solana.account-confusion` variant).
6. **Is the guardian signature count checked against the *current* set size, or a cached one?**
   And is the signature check over exactly the message bytes the executor uses (no re-encoding
   between verify and execute)?
7. **Can the destination calldata call the bridge's own admin functions?** Poly Network 2021:
   the executor could target the `EthCrossChainData` contract and swap the keeper set. Check
   for `toContract != address(this)` / the data-contract exclusion, and for any
   `delegatecall` in the executor.
8. **Is finality assumed, or verified?** A light client that accepts `header.confirmations >= 1`
   on a chain with reorgs can be fed a fork. Look for the confirmation count, and for a
   finalised-checkpoint (beacon) or `finalityDelay` equivalent.
9. **Can the destination mint be capped or paused by one key while the source keeps locking?**
   Then the value is stranded: users locked, wrapped supply unbounded at the other end after
   unpause, and the vault is short. Check `mint` caps vs `lock` caps.
10. **Is a paused/upgraded implementation able to change how existing pending messages are
    executed?** A message signed under version N executed by implementation N+1 with different
    semantics is a replay of intent (see `bridge.message-replay`).
11. **Are wrapped-token addresses validated (canonical only)?** `isWrappedAsset(token)` and
    the token→origin mapping must reject look-alikes; otherwise a fake token with the same
    symbol can be minted and dumped into the bridge's own liquidity.
12. **Does the bridge's own liquidity vault allow `sweep`/`recover`/`execute` by an operator?**
    Every one of these functions has been the actual loss vector in at least one bridge hack —
    treat any owner-callable token movement as a critical unless timelocked.

Sources: https://secureum.substack.com/ ; https://github.com/coral-xyz/sealevel-attacks

## Invariant catalogue

```solidity
// I1 — no message executes twice, ever, on any chain
assert(executions(msgId) <= 1);                       // msgId must include both chain ids + nonce

// I2 — destination supply never exceeds source custody
assert(totalWrappedSupply(dst) <= totalLocked(src) + totalBurned(src) - totalReleased(dst));

// I3 — a message is only executable if its root is trusted *at execution time*
assert(isTrustedRoot(root) == true);                  // root != 0, set by quorum, not by initialize()

// I4 — the executed calldata is the calldata that was verified
assert(keccak(executedPayload) == message.payloadHash);

// I5 — the executor cannot call itself / its admin surface
assert(toContract != address(this) && !isAdminSelector(selector));

// I6 — guardian set changes require the old set's quorum AND a delay
assert(guardianSetVersion_after == guardianSetVersion_before + 1 => approvals_old(oldSet) >= quorum);

// I7 — proof verification is anchored to a header the destination chain has finalised
assert(header.number <= finalisedHeight(chainFrom));
```

I3 is worth writing as a *negative* test: deploy, call the initializer, then assert
`isTrustedRoot(bytes32(0)) == false`. Bridges break at initialisation more often than at
proof time.

## Known-loss table

| Bug class | Typical loss | Examples |
|---|---|---|
| Validator/multisig key compromise | bridge TVL, $60M–$600M | **Ronin** 2022-03, ~$624M (5 of 9 keys, incl. a validator the team had meant to revoke); **Harmony Horizon** 2022-06, ~$100M; **Multichain** 2023-07, ~$125M; **Orbit Chain** 2023-12/2024-01, ~$81M |
| Zero/default trusted root (message spoofing) | chain TVL + copycats | **Nomad** 2022-08, ~$190M (upgrade made `0x00` an acceptable root; every copier could replay) |
| Proof verification not rebuilding the leaf | vault, hundreds of millions | **BNB Bridge** 2022-10, ~$570M (forged IAVL proof) |
| Signature/sysvar verification bypass | minted wrapped assets | **Wormhole** 2022-02, ~$326M (deprecated Solana sysvar path) |
| Executor calling bridge admin | treasury + all locked funds | **Poly Network** 2021-08, ~$611M (keeper-set replacement via `_executeCrossChainTx`) |
| Calldata validation / arbitrary call | partial | **Socket** 2024-01, ~$3.3M (route calldata allowed an unverified user-supplied call) |

Sources: https://rekt.news/leaderboard/ ; https://github.com/SunWeb3Sec/DeFiHackLabs

## Where reviewers waste time

- **"The validator set is centralised"** as a finding. Every bridge is. Reportable only if the
  set can be changed without the documented quorum/delay — then it is a critical about the
  *change path*, not the set.
- **Token decimal/name handling** on wrapped assets — QA unless the mint amount is computed
  from decimals.
- **Gas refunds and fee accounting** on the relayer — medium at best.
- **Failed-message retry UX** — unless retry re-executes without the consumed check.
- **Re-verifying standard libraries** (`OpenZeppelin`) — not the bridge's own code. Diff the
  bridge-specific verifier.
- **Reimplementing the merkle proof library from scratch in the PoC.** Use the bridge's own
  verifier in the test; the question is whether *it* accepts the forged input.

## Reportability test

**Critical**: an unprivileged address mints/unlocks on the destination without a corresponding
source event, or executes a message twice. Show the forged proof/message struct and the exact
verifier line that accepted it.

**High**: a single relayer/guardian can censor or delay (liveness) with user funds stranded;
a replay that requires a privileged relayer (then the trust model matters).

**Medium**: message id omitting a non-security field; a pause that blocks withdrawals with an
unpause path.

**QA**: "2-of-5 multisig" (design), "relayer is centralised" (design), "no message size limit"
(gas).

**Rejected as "known issue"**: the standard defence is "the trust model says X". Counter with
a *path that violates the documented model*: the docs say 4-of-6, the code accepts 3-of-6 after
a guardian-set update; or the docs say roots are set by quorum, the initializer sets `0x00`.

Sources: https://immunefi.com/immunefi-vulnerability-severity-classification-system-v2-3/ ; https://docs.code4rena.com/awarding/judging-criteria/severity-categorization
