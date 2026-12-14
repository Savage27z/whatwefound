# Answer — Exercise 01

**`solve()` accepts any `solver` address and pays `atomicPrice * offerAmount` of `want` out of that solver's balance, so anyone can nominate a third party with a standing allowance and empty it.**

## Ground truth

|  |  |
|---|---|
| DeFiHackLabs PoC | `src/test/2026-09/EtherFiAtomicQueue_exp.sol` |
| Fork | Ethereum mainnet, block `25952623` |
| Exploit tx | `0x7cbe0b4349513fed6d03ba8bf9ed708e10e07a501d10b5f344a25ae10595599b` |
| Verdict in this curriculum | PARTIAL — drain verified on-fork; the repo PoC's Uniswap V4 cash-out leg reverts in this environment |

## Root cause

`solve(offer, want, users, runData, solver)` is `nonReentrant` and iterates users exactly as documented, but nothing ties `solver` to `msg.sender`. For each user it does `offer.safeTransferFrom(user, solver, offerAmount)`, then calls `solver.finishSolve(...)`, then `want.safeTransferFrom(solver, user, assetsToUser)` where `assetsToUser = atomicPrice * offerAmount / 1e18` is read from **the user's own** `AtomicRequest`. So the amount pulled from the solver is chosen by the user, not by the solver.

**The wrong guard / variable, named precisely.** The missing check is `require(solver == msg.sender)` (or an equivalent solver consent/signature) at the top of `solve()`. The wrong variable is `assetsToUser`: it is derived from `users[i]`'s `atomicPrice` but debited from `solver`. Real solvers keep large standing allowances, which is exactly what makes the substitution profitable.

## Call sequence

1. Mint a worthless ERC-20 (`FakeOffer`) and register a request with `updateAtomicRequest(offer = FakeOffer, want = liquidETH, atomicPrice = min(victim liquidETH balance, victim allowance to queue), offerAmount = 1e18, deadline = type(uint64).max)`.
2. For each of the nine victim addresses: `solve(FakeOffer, liquidETH, [attacker], "", victimAddress)`.
3. Inside `solve`: the queue moves 1e18 FakeOffer from the attacker to the victim, calls `victim.finishSolve(...)` (the victims are contracts whose handler returns success without doing anything), then pulls `atomicPrice` liquidETH from the victim to the attacker against the victim's standing allowance.
4. Repeat across all nine addresses — no permission, no signature, no interaction from the victims.
5. Optionally cash out: `PoolManager.unlock()` → swap liquidETH into native ETH across the three V4 liquidETH pools.

## Why the existing guard misses it

The function is guarded against reentrancy and validates each user's request (deadline, `offerAmount`, `inSolve`) — every check is about the *user* being legitimate. The solver side has only the ERC-20 allowance itself as authorization, and an allowance is a standing authorization for an amount, not for a price or a counterparty.

## Fix (minimal, in the protocol's own style)

Require the solver to be the caller (or to have signed the solve), and never source the settlement amount from the counterparty's request alone.

```diff
 function solve(ERC20 offer, ERC20 want, address[] calldata users, bytes calldata runData, address solver)
     external nonReentrant
 {
+    if (solver != msg.sender && !solverConsent[solver][msg.sender]) revert NotSolver();
     for (uint256 i = 0; i < users.length; ++i) {
         AtomicRequest memory userRequest = atomicRequests[want][offer][users[i]];
         ...
     }
```

## Invariant that would have caught it

> For every `solve()` call, the solver's `want` balance may only decrease by an amount the solver itself authorized in this call, and no address may have `want` transferred out of it unless that address appears in `users` with a request it signed for that exact price.

Expressed as a test, that invariant fails on block `25952623` and passes on the fixed code.

## Verified run on this machine

`src/test/2026-09/EtherFiAtomicQueue_exp.sol` compiled and executed the drain on a fork of block 25952623 (attacker contract reached 14.445541086626480232 liquidETH, matching the incident figure), then reverted inside `PoolManager.swap` on the V4 cash-out, so the repo test itself fails here. A minimal independent test of the same mechanism (`solve()` against victim `0x0ec7E8C2DDdEC157589208D19feF4927607CCfD1`) passed on this machine with the real output: victim balance 0.009912991721213508 liquidETH → attacker 0.009912991721213508, victim debited to zero. Treat the on-fork fund movement as verified, the ETH realisation as unverified.

## Common wrong answers and what they miss

- **Calling `solve()` with the attacker as both user and solver** — Moves nothing: the queue transfers between the user and the solver, both of which are the attacker.
- **Claiming `updateAtomicRequest` is unauthenticated** — It is authenticated by `msg.sender` — anyone can set *their own* request, which is by design and harmless.
- **Blaming the ERC-20 allowance mechanism** — The allowance is correct ERC-20 behaviour; the bug is the queue honouring it for a price and counterparty the owner never chose.
