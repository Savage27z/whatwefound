# Detection pattern index

30 classes, one row each. Rank is **how often the class has paid out in practice** (frequency of critical findings across published audits plus named mainnet losses), not severity in isolation. Every class ships three artefacts: `patterns/<class>.md` (narrative + smells + invariants + attack recipe), `semgrep/<class>.yaml` (rules; all 77 validate with `semgrep --validate` and were fired against sample vulnerable contracts), `invariants/<class>.t.sol` (Foundry skeleton: stub + handler + invariants that break on the bug).

Read the row, then open the pack. If you only have five minutes per contract, work top-down: rows 1-8 cover the majority of real losses.

| # | Class | When to look for this (one line) | Highest-loss verified example |
|---|-------|----------------------------------|-------------------------------|
| 1 | `access.missing-modifier` | A state-changing function reads like an admin verb (`set*`, `mint`, `sweep`, `upgrade*`) and its body has no `require(msg.sender == …)` or role modifier. | Gala Games 2024-05, 5B GALA minted (~$21.8M realised) |
| 2 | `logic.accounting-error` | Two variables describe one pot (`totalBorrows` vs `sum(debt)`, `totalAssets` vs `balanceOf`) and one entrypoint forgets to update it. | Euler 2023-03, $197M (also `logic.liquidation-logic`) |
| 3 | `oracle.spot-reserve-manipulation` | A price comes from `getReserves()`/`slot0()`/`balanceOf(pool)` and drives collateral, borrowing power or liquidation. | Mango Markets 2022-10, ~$116M |
| 4 | `logic.share-price-manipulation` | Someone reads a vault/LP `convertToAssets`/`pricePerShare`/`get_virtual_price` as collateral value with no TWAP or deviation band. | Conic 2023-07, $4.2M; Sturdy 2023-06, $0.8M |
| 5 | `reentrancy.cei-violation` | A transfer/`call` happens before the caller's balance or supply is decremented, in one function. | Cream 2021-08, $18.8M |
| 6 | `access.unprotected-init` | An `initialize`/`init`/`setup` sets `owner` or `implementation` and the "already initialised" flag is absent or resettable. | Parity 2017-07/11, ~153k ETH stolen + 514k ETH frozen |
| 7 | `logic.precision-rounding` | Integer `*`/`/` chains in share, fee, interest or price math, especially `(a/b)*c` or mixed 1e6/1e18 scales. | Indexed Finance 2021-10, ~$16M |
| 8 | `oracle.inflation-attack` | A share-based market where `assets = balanceOf(this)` and the first depositor can donate to zero out the next depositor's shares. | Sonne 2024-05, ~$20M; Onyx 2023-11, $2.1M |
| 9 | `logic.liquidation-logic` | `liquidate` computes seizure from prices/decimals, and you must ask: is it really underwater, are units right, can the borrower be the liquidator? | Euler 2023-03, $197M |
| 10 | `logic.unchecked-return` | `token.transfer(...)`/`.call(...)`/`.send(...)` used as a statement, return ignored. | Pickle 2020-11, ~$20M |
| 11 | `oracle.stale-price` | `latestRoundData()` destructured without `updatedAt`/`answeredInRound`, or a keeper-pushed price with no expiry, or an L2 without a sequencer feed. | Moonwell, $1.78M bad debt (mispriced cbETH) |
| 12 | `access.signature-replay` | Authorisation is "who signed this", and the digest lacks a nonce, `chainId`, or `address(this)`. | Anyswap 2021-07, ~$8M |
| 13 | `flashloan.capital-amplification` | A threshold/quorum/eligibility test reads a live balance that can be borrowed for one transaction. | Beanstalk 2022-04, $181M moved |
| 14 | `reentrancy.read-only` | A `view` rate (`getRate`, `get_virtual_price`, `totalAssets`) is consumed by a *second* protocol while the pool is mid-flash-loan. | Sturdy 2023-06; Conic 2023-07 |
| 15 | `logic.reward-debt-mismatch` | MasterChef-style accrual where `_updatePool` is missing on one entrypoint, or `rewardDebt` is set from the wrong amount. | Penpie 2024-09, $27M; Popsicle 2021-08, ~$20M |
| 16 | `access.delegatecall-injection` | A `delegatecall`/privileged forward call whose target or selector is caller-controlled. | Poly Network 2021-08, $611M |
| 17 | `logic.self-reference` | Collateral and debt are the same asset (or an LP containing it), so the health check compares the asset against itself. | Platypus 2023-02, $8.5M |
| 18 | `bridge.message-spoofing` | A bridge trusts a root/signature/proof you can influence — zero root, forged guardian signatures, caller-supplied asset. | Nomad 2022-08, ~$190M; Wormhole 2022-02, $326M |
| 19 | `logic.missing-slippage` | A swap/withdraw leg with `minOut = 0`, no bound parameter, self-referential bound, or `deadline = type(uint256).max`. | no verified single-cause incident (see pack note); SWC-114 |
| 20 | `logic.fee-on-transfer` | `amount` credited after `safeTransferFrom` with no balance-delta measurement, on a token set that can be extended. | no verified single-cause incident (see pack note) |
| 21 | `crypto.merkle-forgery` | Merkle/IAVL proof verification you can feed: unsorted pairs, packed multi-field leaves, empty proofs. | BNB Bridge 2022-10, ~$570M |
| 22 | `crypto.ecdsa-malleability` | Raw `ecrecover` with no low-`s`/canonical-`v` check, and a "used" set keyed on signature bytes. | SWC-117 (no verified EVM incident) |
| 23 | `reentrancy.cross-function` | `nonReentrant` on some entrypoints but not on the one that pays from a contract-wide aggregate. | Penpie 2024-09, $27M; Orion 2023-02, ~$3M |
| 24 | `reentrancy.callback-hook` | The protocol hands control to user code by design (flash-loan receiver, ERC-721/777 hooks) and keeps working afterwards. | Cream 2021-08 (AMP/ERC-777), $18.8M |
| 25 | `dos.unbounded-loop` | A loop bounded by a storage array or user-supplied list, inside a function the protocol needs to succeed. | SWC-128 / SWC-113 (documentation) |
| 26 | `dos.griefing` | One non-cooperating party (reverting `receive`, 1-wei position, refusal to settle) can stall a time-critical flow. | Parity 2017-11 freeze, ~514k ETH |
| 27 | `bridge.message-replay` | Destination executes a proof/message with no consumed-id set written *before* the payout. | no verified single-cause incident (see pack note) |
| 28 | `design.incentive-mismatch` | The *rational* strategy harms the protocol: reflexive collateral, sub-market redemption, emissions without revenue, auction reserve below fair value. | Iron Finance 2021-06 (TITAN → 0) |
| 29 | `crypto.weak-randomness` | `block.timestamp`/`blockhash`/`prevrandao`/`gasleft` used for a draw, trait or selection. | SWC-120 (no verified EVM incident) |
| 30 | `ai.prompt-injection` | An LLM reads third-party text (token symbol, NFT metadata, memo, fetched page) and holds a signer, approval or `execute(target,data)` tool. | OWASP LLM01; Nomad as impact analogue |

## How to use a pack in 10 minutes

1. **Triage with grep.** Run the "Grep / search strings" block from the pack — they are `rg` one-liners, copy-paste ready.
2. **Confirm with semgrep.** `semgrep --config semgrep/<class>.yaml src/`. Every rule is written to fire at most a handful of times per contract; treat hits as "read this function", not "found a bug".
3. **Prove with the invariant.** Copy `invariants/<class>.t.sol` into `test/`, swap the stub for the real contract, keep the handler, and run `forge test`. The invariants are written so that they **fail on the vulnerable shape** and pass once the fix lands — a failing invariant is your PoC.
4. **Weaponise with the recipe.** The attack recipe is ordered by transaction, with the flash-loan and unwind steps spelled out.

## Coverage honesty

- Incident claims are only included where I could verify the article/URL resolves and the description matches. Classes 19, 20, 22, 25, 27, 29, 30 carry an explicit "no verified single-cause incident" note instead of a guessed one — those packs lean on registry entries (SWC-104/107/113/114/117/120/128/121) and specifications (EIP-4626, EIP-712, EIP-2) plus verified incidents used as the nearest analogue.
- Severity in each pack reflects the *class*, not a specific deployment: a `logic.missing-slippage` hit in a keeper-only router is informational; the same hit in a user-facing vault is high.
