# crypto.weak-randomness

**When to look for this:** a contract needs a "random" number — winner selection, NFT trait/rarity assignment, raffle draw, validator or relayer selection, incentive multiplier — and the entropy source is `block.timestamp`, `block.number`, `blockhash`, `block.prevrandao`/`difficulty`, `block.coinbase`, `gasleft()`, or the caller's own address.

## Shape of the bug

Every value visible to a miner/validator *before* inclusion, and every value a caller can influence, is not random — it is a prediction. `keccak256(abi.encodePacked(block.timestamp, block.difficulty, msg.sender))` can be computed off-chain by the attacker for the exact block they will be included in, so they can call only when the outcome favours them (a "selective abort": simulate, and if the result is bad, revert / wait). `blockhash(block.number)` is always `0`; `blockhash(block.number - 1)` is known to the proposer who can reorder. `gasleft()` is attacker-controlled and non-deterministic, so it can be probed via `eth_call`. Used as a prize draw, the attacker wins every time; used as an NFT rarity map, the attacker mints only rare tokens; used for liquidator/relayer selection, they capture the fee.

## Where it lives

- Lottery/raffle/NFT drop contracts (`drawWinner`, `randomize`, `reveal`)
- Gaming (loot boxes, dice, card shuffling)
- NFT trait assignment at mint (`tokenURI` derived from a "random" seed)
- Liquidator/keeper selection, reward multipliers, anti-bot gates
- "Random" account/validator picking in staking or modular DAOs

## Smell list

1. `keccak256(abi.encodePacked(block.timestamp, ...))` or `block.difficulty`/`prevrandao` used as entropy.
2. `blockhash(block.number)` (`0`) or `blockhash(block.number - 1)` seeded into a draw.
3. `uint256(keccak256(abi.encodePacked(msg.sender, block.timestamp))) % n` for winner selection.
4. `gasleft()` or `tx.gasprice` in a randomness expression.
5. A commit-reveal where the "reveal" is submitted by the same party who can choose what to reveal (no missing-reveal penalty).
6. A VRF integration that uses the *request id* or the block hash as the seed instead of the VRF output.
7. A "randomness" derived from the caller's own inputs (`msg.sender`, `_salt` from the user) where the user can grind the salt off-chain.
8. Reveal in the same transaction as the bet (selection is trivially front-run/aborted).

## Grep / search strings

```bash
rg -n --glob '*.sol' 'block\.timestamp|block\.difficulty|block\.prevrandao|block\.coinbase|blockhash\(|gasleft\(\)'
rg -n --glob '*.sol' -i 'random|rand\(|shuffle|seed|lucky|draw|winner'
rg -n --glob '*.sol' 'VRF|requestRandomWords|rawFulfillRandomWords'
rg -n --glob '*.sol' 'commit|reveal'
```

## Invariants to break

1. `assert(winnerPrediction != attackerChosen)` — a fuzz test computing the same "randomness" off-chain must not let the caller pick the outcome (in practice: assert that the winner is not a function of `msg.sender`/`block.timestamp` alone).
2. `assert(distributionUniform over 1000 draws)` — chi-square over simulated blocks: a predictable source shows a degenerate distribution.
3. `assert(noCallerControl)` — for two different `msg.sender`s in the same block, the outcome differs by exactly the caller-controlled term (i.e. the caller can grind).
4. `assert(drawReverts || outcome != worstCase)` under a "simulate and revert if bad" harness.

## Attack recipe

1. Re-implement the contract's randomness formula locally (it is a pure function of block fields).
2. `eth_call` the draw for the next block: vary `block.timestamp` (miner granularity) until the result is favourable.
3. Submit the transaction only when the predicted outcome wins; if the block changes, revert and retry (or use a private relay so the tx lands in a controlled block).
4. For NFT traits: grind `_salt`/`msg.value` off-chain, then mint in a block whose `timestamp`/`blockhash` produces the rarest trait.
5. For liquidation/keeper selection: compute the winning slot and be the only caller in that block; repeat every block to capture the entire fee stream.

## False positives

- Chainlink VRF v2/v2.5 (`rawFulfillRandomWords` with a request-id mapping and `onlyCoordinator`) — the seed is not predictable.
- Commit-reveal with a bonded reveal requirement and a missing-reveal slash (the attacker cannot selectively withhold).
- Randomness only chooses a cosmetic/metadata value with no economic consequence.
- `prevrandao` used as a *tiebreaker* combined with VRF output or with a large commit-reveal set.

## Confirmed examples

1. **SWC-120 – Weak Sources of Randomness from Chain Attributes** (registry): documents `block.timestamp`, `block.number`, `blockhash`, `block.difficulty` and the `keccak256(block.blockhash(block.number - 1), now)` anti-pattern with the "predict and only play when favourable" attack. https://swcregistry.io/docs/SWC-120
2. **Chainlink VRF** — the documented alternative, and the reference for what a request/fulfilment flow must check (`onlyCoordinator`, request id mapping, no seed reuse). Any hand-rolled "randomness" should be diffed against it. https://docs.chain.link/vrf

*Note: I could not verify a named mainnet incident (with a stable public URL) whose published root cause is exclusively weak on-chain randomness; the historical cases are gambling dApps whose post-mortems are largely unavailable. The two references above are verified documentation.*
