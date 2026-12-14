# Triage cases: 46 filings and what happened to them

Every case below is a real submission from a public judging repository, with the claim as filed,
the sponsor/judge response where the record contains one, the verdict recorded in labels, and the
rule a hunter should extract. Nothing here is reconstructed from memory: the URL is the record.

Language conventions:

- **Claim** — the title and severity the warden filed, in the warden's own framing.
- **Response** — verbatim quotes from sponsor or judge where available; `disputed` / `confirmed`
  and severity labels where the platform records the ruling only as a label.
- **Verdict** — the label state at time of writing: `invalid`, `unsatisfactory: <reason>`,
  downgraded to `QA (Quality Assurance)`, `Low/Info` + `Non-Reward` (Sherlock), or upheld.
- **Rule** — the generalisable triage lesson.

Two platform notes that prevent misreading:

- On Code4rena, `unsatisfactory` is the *quality* axis and is applied even to technically-true
  findings. `unsatisfactory: Invalid` means the mechanism or premise is wrong;
  `unsatisfactory: Insufficient proof` means the report did not carry its burden; still-invalid
  findings can be labelled either way. The reason string is the signal.
- On Sherlock's 2025 contest repos the award state is recorded as `Low/Info` + `Non-Reward` when a
  finding is knocked out of the reward pool, and `Invalid` when it is void. There is no judge
  prose in the repo — the label is the ruling.

---

## A. Admin privileges and trusted roles

The single largest rejection family. Every platform assumes privileged actors behave, and only
escalation — an *unprivileged* actor reaching a privileged capability — survives.

### A1. "Permissioned account can forgive loans" — olympus #335

**Claim (2 (Med Risk)):** Increasing or decreasing a debt position via `TreasuryCustodian` lets a
permissioned account forgive loans at the treasury's expense, so a compromised role drains the
protocol.
**Response:** sponsor (0xLienid): *"This is intended functionality as an 'escape hatch' as is
mentioned."* Judge (0xean): *"Closing as invalid, expected functionality."*
**Verdict:** `invalid`.
**Rule:** A privileged capability the design *documents* is not a vulnerability. Before filing
anything that begins "the owner/admin/role can", find whether the capability exists to be used.
If it does and misuse is the only path, it is a QA line at best on C4 and OOS on Immunefi
("privileged addresses … without additional modifications to the privileges attributed").
https://github.com/code-423n4/2022-08-olympus-findings/issues/335

### A2. "A rogue module blocks kernel migration" — olympus #418

**Claim (2 (Med Risk)):** If one module behaves unexpectedly, `_migrateKernel` can be made
impossible with no recovery path, so a single compromised module permanently bricks upgrades.
**Response:** sponsor (ind-igo): *"Would be up to governance and the DAO to prevent something like
this. Nothing to be done in the code, as the issue lacks detail and the recommended steps are very
unclear."*
**Verdict:** `invalid`.
**Rule:** "A trusted actor can break the system" is the definition of centralisation, not of a
bug. It also fails the actionability test: if your recommendation cannot be expressed as a code
change, the finding reads as a design opinion. Note the two failure modes stacked here —
trusted-actor premise *and* no remediation.

https://github.com/code-423n4/2022-08-olympus-findings/issues/418

### A3. "Missing access control override in BoringFactory" — tapioca #1696

**Claim (3 (High Risk)):** `addBigBang` is `onlyOwner`, but the inherited `deploy()` is ungated and
pushes clones into `clonesOf`, so anyone can register a market and corrupt the master-contract
length accounting.
**Response:** pre-sort: *"Invalid"*; judge (dmvt): *"marked the issue as unsatisfactory: Insufficient
quality."*
**Verdict:** `unsatisfactory: Insufficient quality`.
**Rule:** When the "vulnerability" is that a permissionless factory is permissionless, the impact
must be shown, not assumed. `deploy()` is *supposed* to be open; the warden needed to show a
concrete downstream state corruption, which the report never did. Ungated function ≠ vulnerability.

https://github.com/code-423n4/2023-07-tapioca-findings/issues/1696

### A4. "Unrestricted access to critical admin functions" — ethena #714

**Claim (3 (High Risk)):** `SingleAdminAccessControl` never sets an initial admin, so
`DEFAULT_ADMIN_ROLE` is effectively unassigned and anyone can manipulate the access-control state
and drain assets.
**Response:** sponsor (FJ-Riveros) disputed, pointing out the admin is set in `StakedUSDe`'s
initializer. Judge (fatherGoose1): *"The POC simply makes contract calls from the deployer address.
All calls are from the admin."*
**Verdict:** `invalid`.
**Rule:** Read the whole inheritance and init chain before claiming an unset role. A PoC that
calls admin functions *as the admin* proves nothing. The judge's sentence is the test: if every
call in your trace comes from a privileged address, you have demonstrated the feature.

https://github.com/code-423n4/2023-10-ethena-findings/issues/714

### A5. "Malicious owner can set addresses for unsupported chains" — taiko #368

**Claim (2 (Med Risk)):** `AddressManager` lets the owner map addresses to arbitrary chain IDs, so a
malicious owner misroutes cross-chain messages.
**Response:** pre-sort: *"Configuration issue. QA"*; judge (0xean): *"marked the issue as
unsatisfactory: Overinflated severity."*
**Verdict:** `unsatisfactory: Overinflated severity`.
**Rule:** Owner misconfiguration is the canonical QA/OOS shape, and filing it as Medium is
penalised twice — once for the severity and once for judgement. C4 severity docs say it outright:
"Reckless admin mistakes are invalid. Assume calls are previewed"; mistakes unblocked only through
admin error belong in the QA report.

https://github.com/code-423n4/2024-03-taiko-findings/issues/368

### A6. "L2 sequencer can exploit L3 chains via force-inclusion delays" — arbitrum #26

**Claim (2 (Med Risk)):** The sequencer's bounded censorship ability can stall an L3's dispute game
past its window and let it submit arbitrary withdrawals, draining any L3 on top of it.
**Response:** sponsor (godzillaba): *"The force inclusion delay buffer feature prevents this type of
repeated censorship by the sequencer."* Judge (Picodes): *"From the doc and the whitepaper the
7-day delay is intended for finalization on L1, so to me this is at most a misconfiguration issue,
so falls within QA."*
**Verdict:** downgraded to `QA (Quality Assurance)`, `grade-b`.
**Rule:** Platform trust assumptions are part of the threat model. Sherlock states sequencers are
"assumed to operate reliably"; Immunefi puts privileged-address attacks OOS; C4 treats privileged
actors as trustworthy. If the bug needs the sequencer to censor selectively, you are arguing about
a role the platform has already declared honest — and a mitigation you misread becomes evidence
against you.

https://github.com/code-423n4/2024-05-arbitrum-foundation-findings/issues/26

### A7. "Owner can set arbitrary sub-keeper addresses" — oku #56 (Sherlock)

**Claim (Low/Info):** `registerSubKeepers` sets the three sub-keeper contract addresses without
validating them, so a mistaken owner can point automation at arbitrary contracts.
**Response:** `Sponsor Disputed`, `Won't Fix`.
**Verdict:** `Low/Info`, `Non-Reward`.
**Rule:** Input validation *performed by the owner* is not user input validation and not a
security boundary. Sherlock's criteria list "Admin Input/call validation" as not-valid; C4 puts it
in QA. The only version that pays is a permissionless caller reaching the same setter.

https://github.com/sherlock-audit/2025-07-oku-trade-order-types-judging/issues/56

### A8. "Registry is upgradeable despite 'non-upgradeable' docs" — notional #876 (Sherlock)

**Claim (Low/Info):** The docs advertise `AddressRegistry` as a non-upgradeable singleton, but it
inherits `Initializable` and can be deployed behind a proxy and upgraded, contradicting the
promise.
**Response:** `Sponsor Disputed`, `Non-Reward`.
**Verdict:** `Low/Info`.
**Rule:** Documentation/implementation contradiction is a Low/Info at best and only becomes a
vulnerability when you show the *effect* of the upgrade (a handler that can be repointed at a
malicious implementation with user funds behind it). The gap between prose and code is a QA
finding; the gap between code and funds is a bug.

https://github.com/sherlock-audit/2025-06-notional-exponent-judging/issues/876

---

## B. User error and self-harm

The rule across all three platforms: a loss the victim causes themselves, which they could have
previewed, is not a vulnerability. The exceptions are narrow — the user must be *unable* to detect
the harm, or the harm must land on a third party.

### B1. "Admin changes reward token just before the user calls `beat`" — olympus #329

**Claim (2 (Med Risk)):** The heart admin can call `setRewardTokenAndAmount` immediately before a
user's `beat` transaction, so the user receives a different reward than the one they saw.
**Response:** sponsor (Oighty): *"See comment on #313. Same situation on a different function."*
Judge (0xean): *"closing ad dupe of #313 (invalid)."*
**Verdict:** `invalid` (duplicate of an invalid primary).
**Rule:** "The parameters can change between quote and execution" is a user-protection problem the
platform assigns to the user: C4 says "Non-privileged users are expected to preview their
transactions to protect against input mistakes." The only rescue is a path where the user *cannot*
observe the change — e.g. no event and no getter, or the change is atomically inserted by the
attacker.

https://github.com/code-423n4/2022-08-olympus-findings/issues/329

### B2. "Slippage protection silently disabled when modifying an order" — oku #208 (Sherlock)

**Claim (Low/Info):** `_modifyOrder` in `OracleLess` never validates `_minAmountOut`, so an order
can be filled at zero minimum output, breaking the slippage guarantee users rely on.
**Response:** `Sponsor Disputed`, `Won't Fix`.
**Verdict:** `Low/Info`, `Non-Reward`.
**Rule:** A missing check on a *user-supplied* slippage parameter is treated as the user's
responsibility unless the protocol itself writes the value. To escape this bucket you must show
the value is set by the protocol, or that a third party modifies the order — not that the user
could pass `0`.

https://github.com/sherlock-audit/2025-07-oku-trade-order-types-judging/issues/208

### B3. "Zero-amount sweep reverts for some tokens" — oku #163 (Sherlock)

**Claim (Low/Info):** `AutomatedMaster.sweep()` does not check `balanceOf(this) > 0`, so a token
that reverts on zero-value transfers bricks the sweep.
**Response:** `Sponsor Disputed`, `Won't Fix`.
**Verdict:** `Low/Info`, `Non-Reward`.
**Rule:** Weird-token behaviour is out of scope unless the token is named as supported: C4
"All non-standard/weird ERC-20 token and fee-on-transfer token findings are considered out of
scope"; Sherlock "Issues related to tokens with non-standard behaviors … are not considered valid
by default". The USDT carve-out is the only standing exception on C4.

https://github.com/sherlock-audit/2025-07-oku-trade-order-types-judging/issues/163

### B4. "`block.timestamp` deadline is no deadline" — notional #821 (Sherlock)

**Claim (Low/Info):** Swap params use `block.timestamp` as the deadline, so the check always passes
and offers no protection against delayed execution or MEV.
**Response:** `Sponsor Disputed`, `Non-Reward`.
**Verdict:** `Low/Info`.
**Rule:** A no-op guard written by the integrator is a design/code-quality issue. It becomes
Medium only when the protocol's own flow sets the deadline (so users have no way to set a real
one) and you can show a loss. "This pattern is weak" is QA; "this pattern loses 4% on every
liquidation because the protocol hardcodes it" is a finding.

https://github.com/sherlock-audit/2025-06-notional-exponent-judging/issues/821

### B5. "No minimum deposit → rounding to zero → total loss" — allbridge #344 (Sherlock)

**Claim (Medium):** `PortfolioToken` has no minimum deposit, so a small deposit can round down to
zero shares while the assets are taken, and the user loses the full amount.
**Response:** none recorded beyond the label.
**Verdict:** `Invalid`.
**Rule:** Rounding loss that requires the user to choose a dust deposit is both a user-error and a
dust-impact finding — the two caps combined (C4: "Loss of dust amounts … are QA/Low risk";
Sherlock: self-inflicted loss). The version that pays is when *another* user's action rounds the
victim's balance down, or when an attacker can force the rounding at scale.

https://github.com/sherlock-audit/2025-07-allbridge-core-yield-judging/issues/344

---

## C. Centralisation

Centralisation findings have a *home* on Code4rena (the QA report) and no home anywhere else.
The distinction that matters: describing a trust assumption = QA; abusing an untrusted path into
a trusted capability = privilege escalation, which is a real finding.

### C1. "Centralization Risk" — salty #993

**Claim (2 (Med Risk)):** `PriceAggregator` relies on the owner to manage price feeds, so a
compromised owner key manipulates prices.
**Response:** none; the submission is three sentences with the "Detailed description of the
impact" template untouched.
**Verdict:** `unsatisfactory: Out of scope`.
**Rule:** A pure "the owner could be compromised" finding is out of scope as filed. C4's severity
page has a whole section on it: roles are assumed trustworthy, direct misuse belongs in QA, and
only *privilege escalation* is judged by likelihood and impact. Also note the template residue —
it reads as machine-generated and costs quality score on its own.

https://github.com/code-423n4/2024-01-salty-findings/issues/993

### C2. The same concern done correctly — olympus #496

**Claim (QA report, L-01):** Upgrades to the `VOTES` module can lead to governance vulnerabilities;
the module is annotated as a substitute stub, and a naive upgrade can strand vote accounting.
**Response:** `sponsor confirmed`.
**Verdict:** accepted `QA (Quality Assurance)`.
**Rule:** The difference from C1 is form and evidence: a specific module, a specific code comment,
a specific failure mode, filed in the QA report where governance findings belong. On C4 this earns
a share of the QA pool; the same text filed as a standalone Medium earns nothing and risks a
signal penalty.

https://github.com/code-423n4/2022-08-olympus-findings/issues/496

### C3. "Anyone can call `distributeRewards()`" — cap #254 (Sherlock)

**Claim (Low/Info):** No access control on `distributeRewards()`, so any EOA can trigger
distribution, enabling gas griefing, out-of-order distribution and front-running of reward bots.
**Response:** `Sponsor Disputed`, `Won't Fix`.
**Verdict:** `Low/Info`, `Non-Reward`.
**Rule:** Permissionless *triggering* of a function that only moves funds along a fixed path is
griefing with no profit — and where the platform's own severity table has no line for "griefing
with no availability loss", it lands in Low/Info. To promote it you must show a state that keeps
the protocol broken after the attacker stops paying gas (a reverted distribution that cannot be
retried, or a queue that can be permanently poisoned).

https://github.com/sherlock-audit/2025-07-cap-judging/issues/254

---

## D. Known issue and documented behaviour

Two distinct things get conflated here. A *known issue* is one already listed in the README, a
prior audit, or a sponsor's known-issues list — filing it is a rules breach with a defined
penalty. *Documented behaviour* is a sponsor saying "that is what the code is for". Both produce
`invalid`, and both are decided by reading the repo before writing.

### D1. "Recall sends funds to the wrong address" — taiko #300

**Claim (2 (Med Risk)):** During a recall, `refundTo` is ignored and tokens go to the original
sender, so a user recalling from a contract receives nothing.
**Response:** sponsor (adaki2004): *"refundTo is used on the destination chain, as clearly stated in
the natspec documentation… We suppose the `srcOwner` is the one, which every user has control
over."* Judge (0xean) quotes the struct comment — *"Alternate address to send any refund on the
destination chain. If blank, defaults to destOwner."* — then *"Closing."*
**Verdict:** `invalid`, later re-opened to `QA (Quality Assurance)`, `grade-b`.
**Rule:** The NatSpec is the specification. When the field name suggests one semantics and the
comment states another, the comment wins. Read the struct, the modifier list and the docs before
filing; if the code contradicts its own comment, that contradiction *is* the finding and it is a
QA-line at best.

https://github.com/code-423n4/2024-03-taiko-findings/issues/300

### D2. "Re-adding an expired SGX instance is impossible" — taiko #306

**Claim (2 (Med Risk)):** Once an SGX instance expires, `SgxVerifier` cannot re-add the same
address, so a legitimate operator is permanently locked out and proof verification degrades.
**Response:** sponsor (adaki2004): *"I dispute. It is by design. So when an instance expires, the
corresponding … public key (ethereum address) can be leaked, so possibly in danger, hence should
never [be] added back with the same [address] again… due to leaking secrets via side channel /
state-channel attacks."*
**Verdict:** `invalid`.
**Rule:** Security-motivated restrictions look like bugs when you only read the happy path. The
sponsor's rationale turns the "missing feature" into a deliberate safety property. If your finding
requires a design to do something it refuses to do *for stated security reasons*, you need to
defeat the stated reason, not the code.

https://github.com/code-423n4/2024-03-taiko-findings/issues/306

### D3. "User cannot vote twice on a re-used proposal ID" — olympus #421

**Claim (2 (Med Risk)):** After an `Instruction` module update, `userVotesForProposal` carries over,
so a user who voted on proposal 10 cannot vote on the new proposal 10.
**Response:** sponsor (fullyallocated): *"This is intended behavior and state must be migrated
correctly."* Judge (0xean): *"closing as invalid."*
**Verdict:** `invalid`, labelled `sponsor acknowledged`.
**Rule:** `sponsor acknowledged` is not a win. Acknowledging a behaviour and accepting it as a
finding are different labels, and this case shows the gap: the sponsor conceded the state persists
and still called it intended. Keep the distinction in mind when you cite "sponsor acknowledged" in
a later dispute.

https://github.com/code-423n4/2022-08-olympus-findings/issues/421

### D4. "`cleanupOldRollup` misses stakers above 50" — arbitrum #42

**Claim (2 (Med Risk)):** `stakerCount` is assumed ≤ 50 everywhere but nothing enforces it, so a
rollup with more stakers loses the extra entries during cleanup.
**Response:** sponsor (gzeoneth): *"Expected behavior."*, citing the in-code comment *"since we
for-loop these stakers we set an arbitrary limit — we dont expect any instances to have [more]"*.
Judge (Picodes) downgraded to QA.
**Verdict:** `QA (Quality Assurance)`, `grade-b`.
**Rule:** An invariant enforced by prose ("we don't expect") is still an invariant the sponsor
owns. The judge's compromise — QA instead of invalid — is the pattern for "true but low-value":
you get a line and a grade, not a Medium.

https://github.com/code-423n4/2024-05-arbitrum-foundation-findings/issues/42

---

## E. Out of scope

Out of scope is not one rule but five, and they are worth memorising because each has a distinct
tell: unsupported token, unsupported asset, non-standard behaviour, no on-chain effect, and
"the code is upstream".

### E1. "Protocol breaks for a proxy-upgradeable token" — ethena #626

**Claim (2 (Med Risk)):** Ethena supports cbETH; cbETH is a proxy, and a future implementation
upgrade could add fee-on-transfer or rebasing behaviour that breaks `EthenaMinting` and locks
redeemers out.
**Response:** sponsor (FJ-Riveros) disputed. Judge (fatherGoose1): `invalid`.
**Verdict:** `invalid` (with `sufficient quality report` — the writing was fine, the premise was not).
**Rule:** "A token you support might change in the future" is speculative and token-dependent. C4
requires the root cause to be in the in-scope code and caps future-code arguments; unsupported or
weird tokens are OOS by default. The version that pays demonstrates the break *with the current
token implementation*, not a hypothetical upgrade.

https://github.com/code-423n4/2023-10-ethena-findings/issues/626

### E2. "Vault accepts rebasing tokens and loses funds on negative rebase" — taiko #307

**Claim (3 (High Risk)):** `ERC20Vault` accepts any ERC-20, so a bridged stETH position under a
negative rebase leaves insufficient tokens for all holders.
**Response:** judge changed severity to QA; `grade-b` (also grouped as duplicate #288).
**Verdict:** `QA (Quality Assurance)`.
**Rule:** Rebasing tokens are the textbook non-standard token. C4's severity page names
fee-on-transfer and non-standard tokens directly and gives one carve-out (USDT). If the program
does not list the token as supported, the finding is a documentation recommendation.

https://github.com/code-423n4/2024-03-taiko-findings/issues/307

### E3. "Order IDs use predictable entropy" — oku #36 (Sherlock)

**Claim (Low/Info):** `generateOrderId` uses `blockhash(block.number - 1)`, which a sequencer or
miner can influence, undermining uniqueness.
**Response:** `Sponsor Disputed`, `Won't Fix`.
**Verdict:** `Low/Info`, `Non-Reward`.
**Rule:** Weak randomness is only a finding when the randomness decides money. If the value is an
identifier with collision consequences that are themselves unproven, the impact never arrives.
Ask: what does the attacker *win* by predicting this? If the answer is "a duplicate ID that the
protocol rejects", there is no finding.

https://github.com/sherlock-audit/2025-07-oku-trade-order-types-judging/issues/36

### E4. "Stale snapshot lets attacker misclear seized collateral" — notional #887 (Sherlock)

**Claim (Invalid — the warden self-labelled it):** `balanceBefore` is read before external calls, so
an attacker can change collateral in the same block and make the post-liquidation comparison use a
stale value, under-seizing and leaving bad debt.
**Response:** `Sponsor Disputed`.
**Verdict:** `Invalid` (warden's own label accepted).
**Rule:** Occasionally the fastest path to a paid report is an honest self-assessment. Filing under
`Invalid` still records the work; the alternative is a dispute you lose and a reputation cost.
Practically: if the "external call" in your path is a transfer to a trusted token with no hook,
the reentrancy premise is dead.

https://github.com/sherlock-audit/2025-06-notional-exponent-judging/issues/887

### E5. "The authorization check is missing" (it is in the call path) — tapioca #1637

**Claim (2 (Med Risk)):** `SGLLeverage` functions take an arbitrary `from` and perform collateral
trades without checking that `msg.sender` is `from`, enabling unauthorized withdrawals.
**Response:** sponsor (cryptolyndon): *"The check is in `_allowedBorrow()` — `from` needs to either
be, or be authorized by, `msg.sender`."* Pre-sort: *"Insufficient proof"*.
**Verdict:** `invalid`, `sponsor disputed`.
**Rule:** "Missing check" is the highest-risk claim you can make, because one modifier upstream
kills it and takes your credibility with it. Trace the full call path, list every modifier on every
frame, and paste that list into the report. The report also died on quality: no PoC, so a sponsor's
one-line refutation was enough.

https://github.com/code-423n4/2023-07-tapioca-findings/issues/1637

---

## F. Theoretical and conditional

The distinction between Medium and invalid on every platform is whether the stated assumption is
*satisfiable and priced* or *waved through*. These six are the wave-throughs: an assumption that
does not exist yet, an impact that the code prevents, or a mechanism that never reaches value.

### F1. "Minter can censor the GATEKEEPER and mint uncollateralised" — ethena #601

**Claim (3 (High Risk)):** A compromised minter can pay to censor the GATEKEEPER's cancellation
transactions for a prolonged period, minting without collateral beyond the documented $100k loss
cap.
**Response:** judge (fatherGoose1): `invalid`. Warden's rebuttal in-thread: *"This is not a
front-running attack as #170 but a censorship attack… an attack has a 100k censorship budget in each
block."*
**Verdict:** `invalid` (also grouped as duplicate #170).
**Rule:** Censorship arguments need an economic model of the censor, and the platform's threat
model decides whether the censor is even in scope (Ethereum proposers, sequencers, relayers are
assumed live and honest by Sherlock and Immunefi). Here the report *started* from the sponsor's own
loss cap and then argued past it — read the sponsor's stated protection as a bound, not a target.

https://github.com/code-423n4/2023-10-ethena-findings/issues/601

### F2. "Rounding down misclassifies liquidatable wallets" — salty #960

**Claim (2 (Med Risk)):** `findLiquidatableUsers` floors `minCollateralValue` and `minCollateral`,
so wallets sitting on the boundary are misclassified as liquidatable or not.
**Response:** sponsor disputed.
**Verdict:** `unsatisfactory: Overinflated severity`.
**Rule:** Rounding at a boundary is real but its impact is a dust misclassification unless you
show a *band* of material size and that an attacker can target it. C4 caps rounding at QA. The
grading word "Overinflated" is the tell that the warden argued the mechanism but never quantified
the band.

https://github.com/code-423n4/2024-01-salty-findings/issues/960

### F3. "Invariant violated for DAO-owned proposals" — salty #880

**Claim (2 (Med Risk)):** `_userHasActiveProposal[msg.sender]` can be false while the sender has an
active proposal, because the DAO can create proposals without the per-user flag being set.
**Response:** sponsor (the-othernet): *"_userHasActiveProposal is not applicable to the DAO and the
behavior is acceptable."*
**Verdict:** `invalid`.
**Rule:** A broken invariant is only a finding when something reads it. Here the mapping gates user
proposals and the DAO bypasses it by design, so the invariant is scoped to users. State the
*reader* of the invariant in the report: if the only reader is a function the privileged actor
cannot call, there is no impact.

https://github.com/code-423n4/2024-01-salty-findings/issues/880

### F4. "`maxBorrowPart` not scaled to 18 decimals" — tapioca #1584

**Claim (3 (High Risk)):** `maxBorrowPart` is compared against `availableBorrowPart` without
decimal scaling, so liquidations can close the wrong amount and leave bad debt.
**Response:** pre-sort: *"Insufficient proof"*; judge (dmvt): `unsatisfactory: Insufficient proof`.
**Verdict:** `unsatisfactory: Insufficient proof`.
**Rule:** A decimal mismatch is one of the highest-yield bug classes and one of the easiest to
*sound* right about. The bar is a numeric example: show the concrete values in and out with the
asset's actual decimals. Without it, the judge cannot distinguish a real 1e6 vs 1e18 bug from a
misread of `BoringMath`.

https://github.com/code-423n4/2023-07-tapioca-findings/issues/1584

### F5. "Faulty withdrawal logic causes insolvency" — allbridge #351 (Sherlock)

**Claim (High):** `_subWithdraw()` uses a fixed conversion rate for `virtualAmount`, so during pool
losses withdrawals pay out too much and the protocol becomes insolvent.
**Response:** none recorded.
**Verdict:** `Invalid`.
**Rule:** The claim assumes the conversion rate is fixed; if it is derived from current pool state,
the loss is shared and the "insolvency" is the accounting working. Before writing an economic
argument, write the formula down and check it against the function — most rejected DeFi findings
die on one misread variable.

https://github.com/sherlock-audit/2025-07-allbridge-core-yield-judging/issues/351

### F6. "Merkle leaf value handling vulnerability" — taiko #381

**Claim (3 (High Risk)):** Crafting 64-byte leaf inputs bypasses the Merkle integrity check, enabling
feeless minting from the airdrop.
**Response:** pre-sort: *"AI generated"*; the sponsor's reviews were labelled both `confirmed` and
`disputed` in the same thread, with the sponsor later explaining the confirmation was *"just for
trying out how to par[allel] review the findings!"*; judge (0xean): `unsatisfactory: Insufficient
quality`.
**Verdict:** `unsatisfactory: Insufficient quality`.
**Rule:** Vague mechanism plus confident severity plus no code = the exact signature of generated
text. C4 pre-sort names it explicitly (`AI generated`), and the spam policy allows account
suspension. A `sponsor confirmed` label is not a win either — read which label came last.

https://github.com/code-423n4/2024-03-taiko-findings/issues/381

---

## G. No impact

The mechanism can be real and the finding still worthless: nothing of value moves, nothing is
prohibited, or the impact lands only on the person who caused it.

### G1. "BondCallback re-entrancy" — olympus #492

**Claim (2 (Med Risk)):** Withdrawing reserves to `msg.sender` can re-enter through a token hook
before `amountsPerMarket` is updated, letting an attacker read stale accounting or move another
market's assets.
**Response:** peer reviewer (bahurum): *"I'd say this is invalid. Didn't fully get PoC, but `callback()`
is `nonReentrant`, so I would say there is no re-entrancy issue."* Sponsor (Oighty): *"Agree with
@bahurum."* Judge (0xean): *"closing as invalid."*
**Verdict:** `invalid`.
**Rule:** Check the reentrancy guard before writing the trace. The judge here did not need the
PoC — the `nonReentrant` modifier ended the analysis. This is also what "insufficient proof"
looks like from the other side: the warden's own PoC never explained how the guard is bypassed.

https://github.com/code-423n4/2022-08-olympus-findings/issues/492

### G2. "Use Arweave instead of IPFS for token metadata" — ai-arena #1997

**Claim (2 (Med Risk)):** IPFS does not guarantee persistence, so NFT metadata can disappear; Arweave
would guarantee it.
**Response:** pre-sort: *"Informational low QA"*; judge (HickupHH3): *"QA: R"*.
**Verdict:** `invalid`.
**Rule:** "Use a different vendor" is a refactor suggestion, not a vulnerability. Stability of a
decentralised storage layer is an assumption every NFT project makes; to make it a finding you need
an in-scope code path whose failure is caused by the storage layer, not by the choice of layer.

https://github.com/code-423n4/2024-02-ai-arena-findings/issues/1997

### G3. "Orders should be ordered by nonce" — ethena #731

**Claim (2 (Med Risk)):** A pending mint/redeem can execute long after submission because
`invalidatorSlot` ordering is not enforced, so a stale authorisation can land.
**Response:** sponsor (FJ-Riveros): *"This shouldn't present any risk at all."* Judge (fatherGoose1):
*"Agree that this does not impose any risk. QA as it is a useful design recommendation."*
**Verdict:** downgraded to `QA (Quality Assurance)`, `grade-b`.
**Rule:** A design recommendation is worth a QA line and nothing more. The warden's own description
("can be run after a long time") never states a loss; a signer can always refuse to sign again, so
the staleness has no consequence. If the impact sentence has no value in it, the finding has no
severity.

https://github.com/code-423n4/2023-10-ethena-findings/issues/731

### G4. "Reentrancy lets an attacker drain funds" — oku #155 (Sherlock)

**Claim (Low/Info):** `OracleLess.fillOrder()` makes an external call to an untrusted target before
removing the order from `dataSet`, so an attacker re-enters and executes the same order repeatedly.
**Response:** `Sponsor Disputed`, `Won't Fix`.
**Verdict:** `Low/Info`, `Non-Reward`.
**Rule:** The classic CEI shape with no demonstrated value extraction. On every platform, reentrancy
must name the state variable read twice and the value that moves. Note the warden's own title
("Attacker will drain contract funds") did not save it: over-claiming a mechanism you cannot
execute is the most common rejection in the corpus.

https://github.com/sherlock-audit/2025-07-oku-trade-order-types-judging/issues/155

### G5. "Deposit order of operations deposits tokens twice" — allbridge #386 (Sherlock)

**Claim (Invalid):** `deposit()` transfers user tokens to the contract *before* handling rewards, so
the user's tokens are counted in the rewards deposit and a second transfer reverts on insufficient
balance, bricking deposits.
**Response:** none recorded.
**Verdict:** `Invalid`.
**Rule:** A revert in the *attacker's own* call path is not a DoS. For DoS you need a third party
blocked by state the attacker created — and here the revert is the ordinary "insufficient balance"
of a correctly-ordered transfer, meaning the sequence described cannot happen as written.

https://github.com/sherlock-audit/2025-07-allbridge-core-yield-judging/issues/386

### G6. "Pause has no effect on inheriting contracts" — taiko #229

**Claim (2 (Med Risk)):** `TaikoToken` inherits `EssentialContract` but its transfer/mint/burn do not
apply `whenNotPaused`, so pausing the token has no effect on the functions that matter.
**Response:** judge (0xean): `invalid` (grouped as duplicate #53).
**Verdict:** `invalid`.
**Rule:** "The guard is missing" needs a reason the guard should be there. A token that remains
transferable while paused is a design choice unless the protocol's own documentation says pausing
halts transfers. Missing modifier ≠ missing protection: show the incident that occurs during the
pause.

https://github.com/code-423n4/2024-03-taiko-findings/issues/229

---

## H. Duplicate

Duplicate grouping is by **root cause**, not by text: C4 groups findings when "fixing the Root
Cause (in a reasonable manner) would cause the finding to no longer be exploitable". Sherlock groups
by "same root cause … even in different contracts". The cases below show the three outcomes:
grouped-and-paid, grouped-and-downgraded, grouped-and-voided.

### H1. "Dust borrow spam creates unliquidatable positions" — salty #1010

**Claim (2 (Med Risk)):** A borrower can open many sub-dust positions that are not worth liquidating,
leaving the pool with dead debt.
**Response:** sponsor (the-othernet): *"Liquidating underwater positions does not revert. The default
collateral position to borrow USDS is $2500 (adjustable by the DAO). Spamming multiple borrows with
multiple accounts requires this minimum amount deposited to each account."*
**Verdict:** `2 (Med Risk)`, but grouped as duplicate of #279; judge set this as primary first, then
reversed.
**Rule:** The sponsor's refutation is a *cost* argument: the attack requires $2,500 per position.
The judge nonetheless kept Medium, presumably accepting the griefing cost profile — but the
grouping decision mattered more than the severity: being primary vs duplicate is the difference
between a full share and a partial one. When several wardens find the same root cause, the report
that demonstrates *maximum impact* becomes primary.

https://github.com/code-423n4/2024-01-salty-findings/issues/1010

### H2. "Rare attributes can be rerolled" — ai-arena #2031

**Claim (2 (Med Risk), filed as High):** `rarityRank` derives from user-influenced DNA, so a user can
call `reRoll()` until a rare attribute appears.
**Response:** judge upgraded to `3 (High Risk)`, then downgraded to `2 (Med Risk)` and grouped as a
duplicate of #376.
**Verdict:** `2 (Med Risk)`, duplicate.
**Rule:** Severity can move in both directions during judging, and the final number often reflects
the *primary* submission's framing. If you are late to a root cause, your best play is maximum
impact demonstration, not a novel narrative.

https://github.com/code-423n4/2024-02-ai-arena-findings/issues/2031

### H3. "Drain voltage by transferring the fighter NFT mid-battle" — ai-arena #1952

**Claim (3 (High Risk)):** Transferring the fighter NFT after initiating battles drains the
initiator's voltage, because `updateBattleRecord` keys the deduction to the current owner.
**Response:** pre-sort (raymondfam): *"Transfer of NFT is infeasible if NRN has been staked on it."*
then grouped as duplicate of #1846 and #49.
**Verdict:** `invalid` (within the duplicate set).
**Rule:** A duplicate of an invalid is invalid. Being grouped does not purchase validity: the group
takes the primary's verdict. And the pre-sort rebuttal is the pattern to internalise — the attack
was blocked by a transfer restriction in a different contract that the warden never checked.

https://github.com/code-423n4/2024-02-ai-arena-findings/issues/1952

### H4. "`tokenURI` does not revert for unminted tokens" — taiko #299

**Claim (2 (Med Risk)):** `BridgedERC721.tokenURI` returns a value for non-existent IDs, violating
EIP-721's requirement to revert.
**Response:** judge changed severity to QA; grouped as duplicate of #202.
**Verdict:** `QA (Quality Assurance)`, `grade-b`.
**Rule:** Standards compliance is judged by impact, not by the spec: C4 caps "non-compliance with
EIPs" at Low unless a broader impact is demonstrated. Duplicates for spec-compliance items are
common, so this shape usually yields a grade, not an award.

https://github.com/code-423n4/2024-03-taiko-findings/issues/299

### H5. "Two different governance bugs, same fix" — olympus #329 and #313

**Claim (2 (Med Risk)):** Two distinct privileged-configuration front-runs (`setRewardTokenAndAmount`
on `beat`, and the same pattern on another function).
**Response:** sponsor pointed at the earlier issue; judge closed as *"dupe of #313 (invalid)"*.
**Verdict:** `invalid`, duplicate.
**Rule:** Same root cause beats different symptom. C4's test — "if fixing the Root Cause would make
the finding non-exploitable, they are duplicates" — means that two functions sharing one missing
invariant are one finding, and the earlier submission sets its fate.

https://github.com/code-423n4/2022-08-olympus-findings/issues/329

---

## I. Gas

Gas findings are a separate, capped pool on C4 (`G (Gas Optimization)`, graded A/B/C) and simply
not valid anywhere else. The rejection mode is different from the others: it is almost always
*quality*, not validity.

### I1. "Gas optimizations: prefix increment and unchecked blocks" — olympus #497

**Claim (Gas Optimization):** Use `++var` instead of `var++` (5 gas), wrap in `unchecked` (116 gas),
etc.
**Response:** judge (0xean): *"low quality report, closing as invalid."*
**Verdict:** `invalid` (with `G (Gas Optimization)` retained as the category).
**Rule:** A gas report is judged like a QA report — breadth and specificity, with no obvious
hallucinated savings. Generic micro-optimisations with stale gas estimates are the fastest way to
an invalid gas report, and they still cost judging time.

https://github.com/code-423n4/2022-08-olympus-findings/issues/497

### I2. Gas report graded C — ethena #726

**Claim (Gas Optimization):** A markdown report of gas savings linked from the issue body.
**Response:** judge (fatherGoose1) marked `grade-c`, `low quality report`.
**Verdict:** `G (Gas Optimization)`, grade C (the lowest of C4's A/B/C gas grades).
**Rule:** Grade is a function of how many *correct and novel* savings you find, not how many lines
you write. Linking the report body to a file in the repo is accepted on C4 but is a liability on
Sherlock, where "a report that is only a link … is invalid".

https://github.com/code-423n4/2023-10-ethena-findings/issues/726

### I3. Gas report graded B — taiko #378

**Claim (Gas Optimization):** A second gas report in the same contest, graded `G-01` in the published
report.
**Response:** judge (0xean) marked `grade-b`.
**Verdict:** `G (Gas Optimization)`, grade B.
**Rule:** Grades are relative within the contest: the same report can be B here and C next door.
That is the gas equivalent of C4's stated position that judging standards are "informed by the
overall quality of a contest's submissions". Do not read grade B as an absolute quality signal.

https://github.com/code-423n4/2024-03-taiko-findings/issues/378

---

## J. Disputes the warden survived

One case where the sponsor pushed back and the judge sided with the warden — the shape that is
worth escalating — plus the base rate for severity moving up during judging.

### J1. "Token whitelisting proposals can be DoS'd" — salty #991

**Claim (2 (Med Risk)):** Five coordinated addresses can clog the whitelisting queue indefinitely,
blocking new token listing and thereby core protocol functionality.
**Response:** sponsor marked `disagree with severity` then `confirmed`; judge kept Medium, marked
primary and `selected for report` (`M-03`).
**Verdict:** `2 (Med Risk)`, upheld.
**Rule:** This survives on three properties: a *bounded* attacker cost (five addresses), a
*protocol-level* consequence (listing is core), and an *availability* impact — which is exactly the
Medium definition on C4 ("the function of the protocol or its availability could be impacted"). It
is a textbook contrast with C3 (cap #254), where the same "anyone can call" shape had no
availability consequence.

https://github.com/code-423n4/2024-01-salty-findings/issues/991

**Base rate (not a case; it is the label aggregate for the 1,272-issue sample):** 50 issues carry
`upgraded by judge` against 185 carrying `downgraded by judge`. Upgrades happen when the warden's
mechanism is right and the impact was understated — for example a finding filed as Medium whose
replay shows the whole pool draining. The practical lesson: write the *maximum* impact you can
defend, not the most comfortable one; judges will cap you if you overreach, but they rarely rescue
an underreach.

---

## What the 46 cases have in common

| Rejection family | Cases | The one question that decides it |
|---|---|---|
| Admin privileges / trusted roles | A1–A8 | Is the actor privileged *and* acting within its granted capability? |
| User error / self-harm | B1–B5 | Could the victim have seen and avoided this in the normal UI? |
| Centralisation | C1–C3 | Are you describing a trust assumption or an escalation out of it? |
| Known issue / documented | D1–D4 | Does the README, NatSpec, or prior audit already say this? |
| Out of scope | E1–E5 | Is the token/asset/behaviour one the program committed to? |
| Theoretical / conditional | F1–F6 | Is the precondition satisfiable now, and did you price it? |
| No impact | G1–G6 | What value moves, from whom, to whom? |
| Duplicate | H1–H5 | Would one reasonable fix kill both findings? |
| Gas | I1–I3 | Is this a correct, novel, specific saving? |

Three observations from the whole set:

1. **Nearly every rejection is a missing sentence, not a missing bug.** "Which actor", "which
   token", "which docs line", "what value moves" — the judge's first question is answered in the
   report or it is answered against the report.
2. **The judge's reason string is the taxonomy.** `Overinflated severity`, `Insufficient proof`,
   `Insufficient quality`, `Out of scope` tell you exactly which repair would have saved the
   submission. Reading 50 of these is the fastest calibration available, and it is free.
3. **Sponsor pushback is not fatal, silence is worse.** 148 of 1,272 sampled C4 issues carry
   `sponsor disputed`; a large share were still graded. A dispute you answer with code beats a
   dispute you ignore.

---

## Method and limits

**Where the cases come from.** Thirty-four cases are Code4rena `-findings` repositories
(`github.com/code-423n4/<contest>-findings`), which preserve the submission body, the sponsor
comments, and the judge's label actions ("marked the issue as unsatisfactory: Invalid",
"changed the severity to QA", "marked the issue as duplicate of #N"). Twelve are Sherlock
`sherlock-audit/<contest>-judging` repositories, where the public record is the submission body
plus the label set (`Invalid`, `Low/Info` + `Non-Reward`, `Sponsor Disputed`, `Won't Fix`) and the
judge's reasoning is not written into the repo.

**Why not Code4rena's old judging repos.** The historical `code-423n4/<contest>-judging` repos
return 404 as of this writing; the `-findings` repos are the live public record and carry the same
labels and thread. Every URL in this file was checked with an HTTP GET and returned 200 at the time
of writing.

**What is quoted verbatim.** Only text that appears in the thread: sponsor replies, judge replies,
pre-sort notes. Anything labelled `disputed`, `confirmed`, or "downgraded" with no quote is the
platform's label, not a paraphrase of a person.

**Selection bias.** These are cases chosen because they were *judged*, and the sample of C4 issues
used for the calibration numbers is the first 200 issues of each of seven repos, which over-weights
head-of-queue and grouped items. Do not read the percentage shares as a contest-wide rejection
rate; read them as an indication of which rejection families are most common.

**What is deliberately absent.** Gas findings have no attack class in the taxonomy used by
`records.jsonl`, so they appear here as cases but not as records. Immunefi contributes rules
(severity table, OOS list, PoC rules) rather than cases: Immunefi triage outcomes are not published
as a per-finding public record, so any "Immunefi rejected this" story would have to come from a
program's own disclosure, which this corpus does not have.

Machine-readable companions for the finding shapes: `/workspace/out/records.jsonl` (30 records,
tag `triage-case`), which encode the same cases as structured findings with the severity *as
awarded*: `none` means invalid or no award, `low` covers QA, Low and Sherlock `Low/Info`, `medium`
covers Code4rena `2 (Med Risk)`.
