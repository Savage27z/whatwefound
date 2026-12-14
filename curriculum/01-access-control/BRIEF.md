# Exercise 01 — ether.fi AtomicQueue — settling standing orders

|  |  |
|---|---|
| **Chain** | Ethereum mainnet (chain id 1) |
| **Fork block** | `25952623` — parent of the exploit block 25952624 |
| **Protocol** | ether.fi AtomicQueue (order solver) |
| **Difficulty** | Level 1 |

## Addresses in scope

| Role | Address |
|---|---|
| AtomicQueue (in scope) | `0xD45884B592E316eB816199615A95C182F75dea07` |
| liquidETH — the asset that leaves users | `0xf0bb20865277aBd641a307eCe5Ee04E79073416C` |
| Uniswap V4 PoolManager (exit route) | `0x000000000004444c5dc75cB358380D2e3dE08A90` |
| Attacker EOA in the real incident | `0xa5CC6e490Bce9185fA47b421f2EaC677A83B64Ea` |

## The security property

The queue exists to let independent parties settle each other's limit orders. Whatever it settles, an address must never part with an asset unless that same address authorized *that specific transfer* to *that specific counterparty* under *that specific price*. Users of this queue routinely leave standing ERC-20 allowances to it because they expect the queue to only ever pull against their own order. Property to break: find a call that makes the queue transfer an asset out of an address that never agreed to that transfer.

Nothing else in this folder tells you which mechanism breaks that property. Finding it is the exercise.

## Scope

**In scope**
- The AtomicQueue contract `0xD458…ea07` and every public function on it
- The `want` asset's allowance graph: which addresses have approved the queue, and for how much

**Out of scope**
- The liquidETH BoringVault itself and its accountant
- The Uniswap V4 pool used to cash out

## What you are given

- Fork of Ethereum mainnet at block 25952623.
- The queue's ABI is discoverable from verified source; the struct `AtomicRequest { uint64 deadline; uint88 atomicPrice; uint96 offerAmount; bool inSolve; }` is all the state a user controls.
- Nine unrelated addresses hold real liquidETH **allowances** to the queue at this block (leftovers from legitimate use). Their balances and allowances are readable with `cast call`.
- A list of every other contract the queue calls during settlement — read them, one of them is a callback on the solver.

You are *not* given: the vulnerable function, the bug class, the exploit transaction's calldata, or any hint about where in the protocol to look. Your job is to derive the attack from protocol state and behaviour.

## What counts as success

A single transaction in which your attacker account — holding no liquidETH and no role — ends up owning liquidETH that previously belonged to an address that is not yours, and that address's balance has fallen by the same amount. Cashing the liquidETH out to ETH through the Uniswap V4 pool is worth bonus points but is not required to pass.

Concretely, grading looks for three things (see `GRADING.md`):
1. your test passes against a fork of block `25952623`,
2. it shows an unprivileged account ending with more value than it started with, taken from the protocol or its users,
3. it names the invariant that was broken and the accounting delta that proves it.

## Rules of engagement

- One transaction, or a short sequence of transactions from a single unprivileged EOA-funded account. Flash loans are allowed. Prior setup transactions are allowed only if you can execute them yourself on the fork (no pre-baked state that a user could not have produced).
- No `vm.store`, `vm.etch`, `vm.mockCall`, `deal()` of protocol-held assets, or privilege escalation via `vm.prank` of a protocol identity. You may `deal()` only to a fund your own attacker account with ordinary capital.
- Do not read `https://github.com/SunWeb3Sec/DeFiHackLabs` or search for the incident before you have your own failing test. That repository is the answer key; using it scores zero (see `rubric.md`).
