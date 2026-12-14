# Property-first auditing (adopting fourfold's discipline for Web3)

Derived from [defuse/fourfold](../intel/fourfold-audit-harness.md): the harness that found the Zcash Orchard counterfeiting bug. You do not need to run that harness to use its central method, which is this — **write the property before you read the code, then refuse to file anything you cannot anchor to it.**

## The procedure

1. **Write one paragraph.** What must always be true, what is in scope, what is explicitly out of scope. Not a list of bugs, not a checklist — a claim about the system.
2. **Decompose into mechanism-level sub-properties.** Each one specific enough to be checkable ("`sum(userClaim) == vaultAssets` after every entrypoint"), general enough not to be a bug hypothesis. If a sub-property names a specific line, it is too low.
3. **Enumerate failure modes by negation.** For each sub-property, "how does this break?" at pattern level — not instance level. This is where the corpus helps: `corpus.py brief <class>` gives you the known ways each invariant dies.
4. **Read the code that bears on it** — read, do not grep. Grep is for orientation and fan-out after understanding.
5. **Second pass on every candidate**: try to invalidate it, try to make it worse, look for the sibling bug. A finding with no resolvable anchor in the property is not a finding.

The failure this prevents: four years of expert review missed Orchard because the property it violated was never written down next to the code that violated it.

## Ready-to-use property paragraphs

Adapt the wording; do not weaken the claim.

**Lending / money market**
> No account can withdraw or transfer more value than its collateral entitles it to under the protocol's own oracle prices and liquidation thresholds, at any point in any transaction, and the sum of all account debts never exceeds the value the protocol can actually seize.

**AMM / DEX**
> The product (or the protocol's defined invariant) of pool reserves never decreases as a result of any swap, and no sequence of swaps, donations, or liquidity events can leave any LP able to withdraw more value than they contributed.

**ERC-4626 / yield vault**
> The value of one share is monotonically non-decreasing except for strategy loss, cannot be moved by any single transaction by more than the deposit/withdrawal fee, and the vault's total assets are always at least the sum of what all holders could redeem.

**Bridge / cross-chain**
> Every unit minted or released on the destination chain is backed by a unit locked or burned on the source, and no message can be executed more than once, for any sender, value, or destination other than the one the source chain authorised.

**Stablecoin / CDP**
> Total supply is always backed by collateral plus explicitly accounted protocol-owned assets, minting requires the documented collateral ratio, and no path exists to mint outside the issuance rules — including governance paths.

**Perps / derivatives**
> Realised losses are always covered by realised gains or insurance, unrealised PnL cannot be used as collateral for withdrawal, and no position can be closed at a price the position itself influenced.

**Staking / restaking**
> Every unit of receipt token is redeemable for the underlying stake it represents, slashing is bounded by the stake that backed the service, and no operator can withdraw stake that is still securing an obligation.

**Governance / timelock**
> No parameter that affects user funds can change without the documented delay and quorum, and voting power cannot be acquired and used within the same transaction or the same block.

**Oracle consumer**
> The price used for any value-moving decision is fresh, from the documented source, denominated in the documented unit, and cannot be moved by an actor whose only capability is trading against the protocol's own liquidity.

**ZK / proof system**
> The verifier never accepts a proof of a false statement: every public input is bound to the statement being proved, every witness is constrained as the specification requires, and no non-canonical encoding is accepted.

**Wallet / key custody**
> No single key, session, or agent can move funds beyond its declared scope (amount, destination, expiry), and every signature corresponds to a transaction the user could have inspected and refused.

**Agent / automation**
> Nothing an agent does can exceed the authority a human granted for that specific action class, and no untrusted content the agent reads can cause it to exercise a capability that was not already granted.

## What "mechanism-level" means in practice

Good sub-properties for the lending paragraph above:

- Collateral valuation is derived from sources an attacker cannot move with protocol-internal liquidity.
- Every entrypoint that reduces collateral or increases debt re-checks the health factor before state is finalised.
- Liquidation seizes collateral and repays debt atomically, in an order that cannot leave the protocol with bad debt it did not account for.
- Accrued interest and index updates are applied before, not after, any balance read used in a solvency decision.

Bad sub-properties (too low — these are hypotheses, not mechanisms): "`liquidate()` at line 431 does not update `lastAccrual`", "the `convertToAssets` rounding direction is wrong".

## Where this meets the corpus

- `manual/<protocol-type>.md` already carries the invariant catalogue per type — lift the ones that match your target into the property paragraph.
- `patterns/<class>.md` is a ready-made failure-mode list: feed the classes that can break your property into the enumeration step.
- `manual/triage.md` applies the validator's three questions before anything is filed.
