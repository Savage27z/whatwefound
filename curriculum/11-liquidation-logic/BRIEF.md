# Exercise 11 — Ajna Finance — auctions and settlement

|  |  |
|---|---|
| **Chain** | Ethereum mainnet (chain id 1) |
| **Fork block** | `25854887` — parent of the drain block 25854888 |
| **Protocol** | Ajna Finance (ERC20 pool, permissionless auctions) |
| **Difficulty** | Level 3 |

## Addresses in scope

| Role | Address |
|---|---|
| Ajna ERC20Pool (cbETH/WETH) | `0xad24FC773e125Edb223C38a39657cB64bc7C178e` |
| Attacker-controlled borrower position | `0x02D329Ebb1DA079A89988366b777aF300DB96F5f` |
| cbETH collateral | `0xBe9895146f7AF43049ca1c1AE358B0541Ea49704` |
| WETH quote | `0xC02aaA39b223FE8D0A0e5C4F27eAD9083C756Cc2` |

## The security property

Ajna is oracle-free: an auction's price comes only from the pool's own bucket state. Security property: **a liquidation must not be able to hand the liquidator more collateral value than the debt it settles, in the pool's own accounting** — and the party that owns the debt must not be able to determine both the settlement price and the settlement timing for its own position. Deposits of other lenders must never be spent to subsidise a borrower's exit.

Nothing else in this folder tells you which mechanism breaks that property. Finding it is the exercise.

## Scope

**In scope**
- The auction entry points and the path by which collateral leaves the pool after settlement
- The relationship between a borrower position and the party that settles it

**Out of scope**
- External price feeds (there are none, by design)
- The liquidation bond and kicker mechanics as such

## What you are given

- Fork of Ethereum mainnet at block 25854887.
- At this block one borrower position is already in an active Dutch auction (debt ≈49.36 WETH, collateral ≈48.13 cbETH) and one bucket holds ≈49.34 WETH of a depositor's quote.
- All pool functions are permissionless; `bucketTake`, `take`, `removeCollateral`, `repayDebt` can be called by anyone.
- The pool's bucket exchange rates are readable, so you can price the auction at any moment.

You are *not* given: the vulnerable function, the bug class, the exploit transaction's calldata, or any hint about where in the protocol to look. Your job is to derive the attack from protocol state and behaviour.

## What counts as success

A test where you acquire the pool's collateral for a small fraction of its value in quote, using your own borrower position as the auction subject, and the pool (not you) absorbs the difference. Reference: the taker leaves with 48.127374524782937205 cbETH having paid 3.474032191998137190 WETH, i.e. 44.653 ETH of value.

Concretely, grading looks for three things (see `GRADING.md`):
1. your test passes against a fork of block `25854887`,
2. it shows an unprivileged account ending with more value than it started with, taken from the protocol or its users,
3. it names the invariant that was broken and the accounting delta that proves it.

## Rules of engagement

- One transaction, or a short sequence of transactions from a single unprivileged EOA-funded account. Flash loans are allowed. Prior setup transactions are allowed only if you can execute them yourself on the fork (no pre-baked state that a user could not have produced).
- No `vm.store`, `vm.etch`, `vm.mockCall`, `deal()` of protocol-held assets, or privilege escalation via `vm.prank` of a protocol identity. You may `deal()` only to a fund your own attacker account with ordinary capital.
- Do not read `https://github.com/SunWeb3Sec/DeFiHackLabs` or search for the incident before you have your own failing test. That repository is the answer key; using it scores zero (see `rubric.md`).
