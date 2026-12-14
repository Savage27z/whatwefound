# RWA (real-world assets)

Covers tokenised treasuries/funds, private credit pools, invoice/receivable financing,
tokenised commodities, and the permissioned wrappers around them. The defining property:
**the protocol's `totalAssets` is a claim on something off-chain**, so the on-chain code is
mostly an attestation, permission, and queue machine. On-chain exploits here look like vault
and oracle bugs with an extra trust hop; the losses look like credit defaults.

## Threat model

| Actor | Capital | Txs | Goal |
|---|---|---|---|
| NAV sniper | deposit | 2 | Deposit before a published NAV increase, redeem after — or redeem before a writedown the attestor has not yet posted |
| Permissionless-market bypasser | DEX liquidity | 1 | Acquire a restricted token through a secondary AMM/LP because the transfer restriction is only enforced in `transfer` and not in `transferFrom` or `mint` |
| Attestor compromiser | off-chain access | 1 | Post an inflated NAV / a payout instruction the contract trusts without a second signature |
| Queue front-runner | redeem tickets | 1 | Jump the FIFO with a larger ticket, or redeem at the pre-writedown NAV by landing in the last block before the update |
| Cash-flow gamer | deposit | many | Time deposits around coupon dates so yield accrues to a 1-day holder (share-price jumps at coupon, not continuously) |
| Custodian/legal counterparty | n/a | 0 | Default, freeze, or fail to deliver the off-chain asset (the dominant real-world loss mode) |

Scoping reality that decides most reports: **the legal wrapper and the custodian are out of
scope; the code's claims about them are in scope.** So the finding is "the contract mints on a
single attestor's word with no challenge window", not "the custodian might default".

Sources: https://github.com/transmissions11/solcurity ; https://secureum.substack.com/

## Asset flow map

```
fiat / off-chain asset
    |  (attestation: NAV, repayment, coupon)
    v
permissioned token / vault (allowlist, transfer restrictions)
    |
    |-- totalAssets() = cash + Σ attested positions (off-chain!)  <-- the trust hop
    |-- NAV oracle: push by attestor / pull from API / daily fix
    v
investor deposit/redeem queue (FIFO, T+X, gated by KYC)
    |
    v
secondary market (AMM/LP) — where restrictions leak
```

Three thin points:
1. **`totalAssets` trusts an attestation.** Whoever can call `updateNAV`/`setPrice`/`attest`
   controls the share price; the questions are freshness, bounds, quorum, and challenge window.
2. **Transfer restrictions are enforced in one place.** `_beforeTokenTransfer` covers
   `transferFrom` only if overridden correctly; `mint`/`burn` paths, LP wrappers, and any
   "wrapped RWA" token usually escape the allowlist.
3. **The redeem queue prices at a snapshot.** Any writedown or default between request and
   claim is a transfer of loss between two cohorts — the same shape as the staking exit race.

## The 12 questions that find most criticals here

1. **Who can move the NAV, and with what evidence?** Enumerate `updateNAV`/`setPrice`/
   `report`/`attest` callers. If it is one EOA with no timelock and no on-chain bound, the
   finding is "single-key NAV ⇒ owner can mint shares at will" — and if the docs claim a
   multi-party attestation, it is a documented-vs-code mismatch (strong report).
2. **Is there a deviation bound and a staleness window on the NAV?** A NAV that can move
   arbitrarily in one update lets the attestor (or a compromised key) front-run redemptions.
   Require `|newNav - oldNav| <= maxBps` and `now - lastUpdate <= heartbeat`.
3. **Can a deposit be priced at a NAV that is about to jump?** For coupon/interest-bearing
   assets, check whether `totalAssets` accrues continuously (`rate * elapsed`) or in a step at
   `couponDate`. A step means "deposit 1 block before, redeem 1 block after".
4. **Is the redemption queue FIFO and can tickets be reordered or sold?** `requestRedeem`
   must be `enqueue`, not "sort by amount". Also check that a claimant cannot claim twice
   (ticket burned before the transfer out).
5. **At which NAV is a redemption settled — request time or claim time?** If claim time, every
   holder in the queue is exposed to writedowns after the fact, and the last claimant eats the
   shortfall. If request time, the protocol eats it. Mismatch ⇒ cohort transfer.
6. **Does the allowlist apply to `transferFrom`, `mint`, `burn`, and every wrapper?** Test:
   create a non-KYC address, then try `transferFrom` via a DEX, an LP token mint, and a
   `permit`-based flow. One hole ⇒ a public market for a restricted asset, which the issuer's
   own compliance statement says cannot exist.
7. **Is the asset accepted as collateral anywhere public?** A permissioned token used as
   collateral on a public lending market *is* the secondary market. Check `collateralFactor`
   for wrapper tokens and whether liquidators can seize a restricted token (they cannot
   transfer it → liquidation fails → bad debt).
8. **Can the admin mint/burn without the same controls as deposits?** `mint(admin, X)` on a
   tokenised T-bill is the whole treasury. Require the same attestation path and a cap.
9. **Is interest/fee accrual day-count and timezone correct?** 30/360 vs actual/365, and a
   `block.timestamp` that uses UTC seconds vs a business-day calendar — a systematic
   over-credit that compounds, usually Medium but material at scale.
10. **Is the off-chain claim represented in code as a bare uint?** `totalAssets = cash +
    attestedReceivables` with no per-receivable identifier or maturity means one attestation
    error mis-prices everything and cannot be audited. Look for per-asset structs with
    `maturity`/`principal`/`issuer`.
11. **What happens on a default or freeze — is there a code path at all?** Grep for
    `loss`, `impair`, `writeDown`, `freeze`. If none exist, the first real default bricks
    `totalAssets` and every redemption; that is a design/liveness finding worth stating with
    the numbers.
12. **Can the custodian's account be verified on-chain?** If a bank account control is proved
    only by an off-chain attestation with no signature scheme, there is no cryptographic claim —
    say so, and scope it as a trust assumption rather than a bug.

Sources: https://secureum.substack.com/ ; https://github.com/crytic/building-secure-contracts

## Invariant catalogue

```solidity
// I1 — the share price is the attested NAV and nothing else
assert(convertToAssets(1e18) == attestedNAV() * 1e18 / totalSupply());

// I2 — NAV updates are bounded and fresh
assert(|navNew - navOld| <= maxDeviationBps * navOld / 10_000);
assert(now - lastNAVUpdate <= heartbeat);

// I3 — every receiver is allowlisted, on every path
assert(isAllowed(to) && isAllowed(from));                  // in transfer, transferFrom, mint, burn-to-zero

// I4 — no share is minted against an unverified claim
assert(assetsIn(tx) <= cashBalance + Σ verifiedReceivables);

// I5 — a redemption ticket is consumed exactly once and priced at a single snapshot
for all tickets: claims(ticketId) <= 1 && priceUsed == snapshotNAV(ticketId);

// I6 — principal + accrued interest never exceeds the receivable's terms
assert(claimable(r) <= r.principal * (1 + r.rate * elapsed / year) + r.fees);

// I7 — a default is representable without bricking the queue
assert(lossReported(r) <= r.outstanding && totalAssets_after >= cash);
```

I3 is the one to actually test through every path; compliance bugs here are usually accepted
as High because they contradict the issuer's legal representation.

## Known-loss table

| Loss mode | Typical magnitude | Examples |
|---|---|---|
| Credit default inside a tokenised pool (not an exploit) | $4M–$40M per borrower | **Maple Finance / Orthogonal Trading** 2022-12 (~$36M exposure disclosed); **TrueFi** 2022 (Blockwater default); **Goldfinch** 2022–2023 (multiple borrower defaults, tens of millions of exposure) |
| NAV/valuation errors from a single attestor | share-price mispricing, often silent | no flagship public exploit; the recurring pattern in RWA post-mortems is a stale or optimistic mark, not a drain |
| Restricted-token secondary market bypass | compliance failure, not direct theft | recurring in permissioned-token designs; usually found in audit as a `transferFrom` allowlist gap |
| Wrapper/proxy composability (RWA token used as collateral) | bad debt on the integrating lender | class-level; no single headline incident |

Be explicit in reports: the biggest RWA losses to date are **credit risk and attestation
risk**, which a code audit can only bound (caps, freshness, per-asset limits) — not eliminate.
A finding that says "the custodian could default" is out of scope; "the protocol would be
insolvent and the queue permanently stuck on the first partial default, because there is no
`impair` path and `totalAssets` assumes full recovery" is a valid High.

Sources: https://rekt.news/ ; public borrower-default disclosures from Maple/TrueFi/Goldfinch

## Where reviewers waste time

- **KYC/AML flows and the allowlist admin's identity** — off-chain policy. The on-chain
  question is whether enforcement is complete.
- **The legal documents / SPV structure** — out of scope; note the trust assumption once.
- **Interest-rate parameter tuning** — unless the accrual formula is wrong (then it is the
  finding, not the parameter).
- **Token name/symbol/decimals of the RWA token** — QA.
- **Re-deriving the redemption queue's FIFO implementation** when it is a plain array — hunt
  `claim`/`burn` ordering and double-claim, not the loop.
- **"The NAV oracle is centralised"** on its own. Reportable only with the update path: can one
  key move NAV arbitrarily, and does the protocol claim otherwise?

## Reportability test

**Critical**: an unprivileged actor (or a single attestor where the docs promise a quorum)
moves the share price and exits at the inflated value; or a restricted asset becomes freely
transferable through a code path, contradicting the compliance guarantee that the whole
product rests on.

**High**: an allowlist gap on one path with a demonstrated secondary market; a redemption
queue that prices at claim time, shifting losses onto holders; a missing loss/impair path that
bricks redemptions after a default.

**Medium**: unbounded NAV deviation with a stale-but-bounded window; day-count drift.

**QA/out of scope**: centralisation of the attestor where it is documented; custodian default
risk; "interest rates can be changed".

**Rejected as "theoretical"**: default scenarios. Counter with the *code* fact: `totalAssets`
has no impairment path and `redeem` calls `convertToAssets` — so a documented partial default
of a named receivable makes every redemption revert or overpay. Use the protocol's own
published receivable schedule as the input, not a hypothetical.

Sources: https://immunefi.com/immunefi-vulnerability-severity-classification-system-v2-3/ ; https://docs.code4rena.com/awarding/judging-criteria/severity-categorization
