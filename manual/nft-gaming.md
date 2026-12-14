# NFT / Gaming

Covers marketplaces and order books (Seaport/Wyvern shape), ERC-721/1155 mints, rental and
scholarship contracts, loot/randomness mechanics, on-chain game state, and NFT-collateral
lending. The defining property: **ownership is a mapping and a callback**, so every transfer
is an opportunity for re-entry, and every signature is an opportunity for replay.

## Threat model

| Actor | Capital | Txs | Goal |
|---|---|---|---|
| Order replayer | one valid signed order | 1 | Fill the same order twice, or on a second chain/marketplace, because the status flag excludes a field |
| Mint farm | gas | 1 | Re-enter `mint` from `onERC721Received`/`onERC1155Received`, or mint beyond cap with a batch overflow |
| Randomness grinder | reverting calls | many | Predict/choose `blockhash`/`prevrandao`/`block.timestamp` output, or revert until a rare roll lands |
| Rental attacker | rental fee | 1 | Sub-rent / re-list a rented NFT, or use it as loan collateral, because the borrower's rights are not distinguished from ownership |
| Marketplace attacker | listing price | 1 | Fill against an order whose price field differs from what the seller believed (stale listing, mutable price source, wrong `consideration` item) |
| Collateral attacker | floor sweep | 1 | Push a thin NFT floor down, trigger liquidations, buy the collateral at a discount |

Severity hinge for NFT work: **the asset is unique and the market is thin**, so "price
manipulation" that would be Medium for a fungible token is often Critical here because a
$50k sweep moves a floor 40% and liquidates a $2M loan book.

Sources: https://github.com/transmissions11/solcurity ; https://docs.soliditylang.org/en/latest/security-considerations.html

## Asset flow map

```
minter --ETH--> mint function --> tokenId assignment (counter / enumerable index / hash)
                                      |
owner --approve/setApprovalForAll--> marketplace transferFrom / safeTransferFrom
                                      |
                                      +--> onERC721Received / onERC1155Received (callback!)
                                      v
                              secondary sale: order {offerer, consideration, nonce, zone, deadline}
                                      |
                              royalty splitter, fee recipient
```

Three thin points:
1. **`safeTransferFrom` calls the receiver.** Any contract can be the receiver; if the
   marketplace's state update happens after the transfer, the receiver re-enters `buy`/`fill`.
2. **The order is a signed *intent* with a lifetime.** If `deadline` is unbounded, or the
   cancel path only affects the marketplace's off-chain store, the on-chain order stays
   fillable forever.
3. **Rental splits ownership from use.** The rental contract must never hold `approve`-level
   rights that the borrower can redirect, and must distinguish "owner" from "user" in every
   check that matters (liquidation, listing, collateral).

## The 12 questions that find most criticals here

1. **Does the filled-order record key on the full order hash including marketplace, chain,
   nonce, and every consideration item?** `orderStatus[orderHash] = true` must be set *before*
   the transfer. A hash that omits `zone`/`salt`/`consideration[]` allows a mutated replay.
2. **Can a cancelled-but-unexpired order still fill?** Check the on-chain cancel
   (`cancel(orderHash)` by the offerer) and whether `deadline == 0` means "never expires".
   OpenSea's 2022 stale-Wyvern-order incident is exactly this: off-chain-only cancellation.
3. **Is `mint` reentrancy-safe?** `_safeMint` → `onERC721Received` → `mint` again before the
   supply counter increments gives unlimited mints. Check the increment (`_currentIndex++`)
   happens *before* `_safeMint`.
4. **Is the mint cap enforced against the counter or against `totalSupply()` of an enumerable
   extension?** Enumerable `totalSupply` is O(1) but `tokenByIndex` is O(n) — a cap derived from
   a secondary structure can drift after burns.
5. **What is the randomness source?** `blockhash(block.number-1)`, `block.prevrandao`,
   `block.timestamp`, `gasleft()`, `tokenId` derived from `keccak(blockhash)` — all miner/validator
   influenced or predictable; a commit-reveal or VRF is the only acceptable source. Also check
   whether a *reverting* mint refunds the request (allowing grinding).
6. **Does the mint refund path allow repeated attempts?** If a failed roll reverts the whole
   tx, the attacker pays gas and retries → the roll is a lottery with unlimited tickets priced
   at gas. Quantify: `expectedValue = P(rare) × value - gas`.
7. **Can the borrower in a rental contract call `transferFrom` or `approve`?** Look for the
   rental storing the NFT in the rental contract (then the borrower has no approval) vs
   `setApprovalForAll` to the borrower (then they can redirect it to themselves). The latter
   is an instant theft.
8. **Is the ERC-1155 `onERC1155Received` path re-entered in a marketplace `buy`?** A token that
   implements both ERC20 and ERC1155 can be passed as the "payment" in one path and trigger the
   callback in the other — Revest's shape.
9. **Does the marketplace validate `tokenId ∈ order` against the actual transfer?** A `consideration`
   of ERC20 + a `offer` of ERC721 where `tokenId` is 0 lets a fill take the wrong token when
   the order omitted it.
10. **Is the NFT collateral's price the floor from a single thin market?** For NFT lending,
    the floor is one sweep away; check `TWAP`, `min(collectionFloor, lastSale)`, and the
    liquidation bonus against a 5-block sweep cost.
11. **Can a game's settlement be replayed across matches/seasons?** Server-signed results
    must bind (matchId, season, nonce, chainId) — an unbound signature is replayable until the
    end of time.
12. **Does the game read `block.timestamp` for cooldowns/rewards, and can a validator nudge it?**
    A ±15s window matters when the reward is "first to finish"; combined with the RNG question
    it becomes a validator-extractable value stream.

Sources: https://eips.ethereum.org/EIPS/eip-721 ; https://secureum.substack.com/ (NFT/ERC721 pitfalls)

## Invariant catalogue

```solidity
// I1 — supply accounting
assert(totalSupply == minted - burned);
assert(minted <= MAX_SUPPLY);                              // enforced before _safeMint, not after

// I2 — an order fills at most once
for all orderHash: fills(orderHash) <= 1;                  // set BEFORE transferFrom

// I3 — the filler pays what the offerer signed
assert(paidByFiller == order.considerationTotal);           // including every item, incl. fees/royalties

// I4 — the receiver callback cannot mint
assert(totalSupply_afterCallback == totalSupply_beforeCallback);  // unless the callback is a legit mint

// I5 — rental: user rights < owner rights
assert(!isApprovedForAll(owner, borrower) && !borrowerCanTransfer(tokenId));

// I6 — randomness is not derivable from chain data at mint time
assert(!uses(blockhash, prevrandao, timestamp, gasleft) || isCommitReveal || isVRF);

// I7 — NFT collateral is valued conservatively
assert(loanValue <= floorTWAP * liquidationThreshold && sweepCost5Blocks > profitFromLiquidation);
```

I2 and I4 are the two that produce the most $ in this category; test both with a malicious
receiver contract and a duplicated fill.

## Known-loss table

| Bug class | Typical loss | Examples |
|---|---|---|
| Stale/off-chain-cancelled order still fillable on-chain | $1M–$2M per wave | **OpenSea legacy Wyvern orders** 2022-01/02, ~$1.7M in stolen NFTs |
| Dual-interface (ERC20/ERC1155) callback reentrancy | ~$2M | **Revest Finance** 2022-03, ~$2M (reported) |
| NFT-collateral death spiral / bad debt | loan book, $10M+ | **BendDAO** 2022-08 (BAYC floor fall, near-insolvency, bad debt) |
| Randomness / block-stuffing in game mechanics | prize pot | **FOMO3D** 2018-08 (block-stuffing captured the pot) |
| Gaming wallet key compromise | $100M+ | **Vulcan Forged** 2021-12, ~$140M (private keys) |

Sources: https://rekt.news/leaderboard/ ; https://github.com/SunWeb3Sec/DeFiHackLabs

## Where reviewers waste time

- **Royalty enforcement** — a *policy* problem; not paying royalties is not theft of user
  funds. QA.
- **Metadata/`tokenURI` mutability and IPFS pinning** — QA unless settlement depends on metadata.
- **ERC-721 `supportsInterface` booleans** — QA.
- **Mint price / allowlist merkle design** for a public mint — the finding is a merkle leaf
  without `msg.sender` binding, not the price.
- **`transferFrom` vs `safeTransferFrom` style comments** — only matters at the reentrancy
  boundary you already found.
- **Re-deriving the Seaport/Wyvern order struct** — hunt the *validation* (hash inputs,
  `orderStatus` set order, `_validateOfferer`) rather than the struct.
- **Front-running a mint as MEV** — unless the mint is the protocol's revenue and the attacker
  bypasses a per-wallet cap; then report the cap bypass, not the gas war.

## Reportability test

**Critical**: an unprivileged actor obtains an NFT/token they did not pay for, mints beyond
supply, or duplicates a fill — with the exact order struct or callback in the PoC.

**High**: a rental/approval flaw where the borrower can move the asset; collateral valuation
that is sweep-manipulable with a quantified cost.

**Medium**: randomness grind with a bounded EV; a cap bypass requiring a coordinated
multi-wallet mint.

**QA**: royalty bypass, metadata mutability, "mint can be front-run".

**Rejected as "user error"**: a victim signing an order with `deadline: 0`. Counter with the
protocol's own promise: if the marketplace documents cancellation and the cancel path cannot
reach the on-chain order, the user did what the UI told them to do — that is the finding.

**Rejected as "known issue"**: "old orders can be filled" is known. The new instance is
"orders created *after* the mitigation still omit `zone` in the hash, so a zone-restricted
order can be filled by any zone" — specificity wins.

Sources: https://immunefi.com/immunefi-vulnerability-severity-classification-system-v2-3/ ; https://docs.code4rena.com/awarding/judging-criteria/severity-categorization
