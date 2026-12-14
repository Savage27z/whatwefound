# Exercise 09 — Sturdy Finance — LP collateral and its price

|  |  |
|---|---|
| **Chain** | Ethereum mainnet (chain id 1) |
| **Fork block** | `17460609` — parent of the exploit block 17460610 |
| **Protocol** | Sturdy Finance (lending market with Balancer LP collateral) |
| **Difficulty** | Level 3 |

## Addresses in scope

| Role | Address |
|---|---|
| Sturdy lending pool | `0x9f72DC67ceC672bB99e3d02CbEA0a21536a2b657` |
| Sturdy oracle | `0xe5d78eB340627B8D5bcFf63590Ebec1EF9118C89` |
| Balancer B-stETH-STABLE pool | `0x32296969Ef14EB0c6d29669C550D4a0449130230` |
| Lido steCRV | `0x06325440D014e39736583c165C2963BA99fAf14E` |
| csteCRV / cB-stETH-STABLE (collateral tokens) | `0x901247D08BEbFD449526Da92941B35D756873Bcd / 0x10aA9eea35A3102Cc47d4d93Bc0BA9aE45557746` |

## The security property

A protocol that prices a third-party LP token from that third party's own state is trusting a number that is only meaningful *between* transactions. Security property: **no protocol state that determines a user's solvency may be readable in an inconsistent form by a contract that is being called back mid-operation** — and no user may change their collateral composition while such an inconsistent read is in progress. An exploiter should not be able to temporarily raise the value of their collateral, drop a different collateral, and keep both benefits.

Nothing else in this folder tells you which mechanism breaks that property. Finding it is the exercise.

## Scope

**In scope**
- The price path for LP-token collateral and every collateral-management entry point
- The join/exit behaviour of any pool whose token is accepted as collateral

**Out of scope**
- Lido/Curve stETH mechanics
- Whether the LP token is a reasonable collateral at all (it is, under a correct price)

## What you are given

- Fork of Ethereum mainnet at block 17460609.
- You can borrow 50,000 wstETH and 60,000 WETH from Aave v3 and use the Balancer Vault directly. The Stableswap `exitPool` call sends ETH to your contract before it finishes.
- `SturdyOracle.getAssetPrice(cB_stETH_STABLE)` is a public view; you can print it before, during and after an exit.
- Sturdy accepts both `csteCRV` and `cB-stETH-STABLE` as collateral, and lets a user toggle each one's collateral status.

You are *not* given: the vulnerable function, the bug class, the exploit transaction's calldata, or any hint about where in the protocol to look. Your job is to derive the attack from protocol state and behaviour.

## What counts as success

A single transaction in which you deposit two collaterals, borrow against them, and walk away with the second collateral *and* the first still intact, with the protocol absorbing the shortfall. Reference run converts a 513 WETH debt into ~106 wstETH + ~120 WETH of recovered value.

Concretely, grading looks for three things (see `GRADING.md`):
1. your test passes against a fork of block `17460609`,
2. it shows an unprivileged account ending with more value than it started with, taken from the protocol or its users,
3. it names the invariant that was broken and the accounting delta that proves it.

## Rules of engagement

- One transaction, or a short sequence of transactions from a single unprivileged EOA-funded account. Flash loans are allowed. Prior setup transactions are allowed only if you can execute them yourself on the fork (no pre-baked state that a user could not have produced).
- No `vm.store`, `vm.etch`, `vm.mockCall`, `deal()` of protocol-held assets, or privilege escalation via `vm.prank` of a protocol identity. You may `deal()` only to a fund your own attacker account with ordinary capital.
- Do not read `https://github.com/SunWeb3Sec/DeFiHackLabs` or search for the incident before you have your own failing test. That repository is the answer key; using it scores zero (see `rubric.md`).
