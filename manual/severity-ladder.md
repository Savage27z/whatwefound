# The severity ladder, as actually applied

How Critical / High / Medium / Low get decided on Code4rena, Sherlock and Immunefi — the
arithmetic, the ceilings, and the places the three platforms disagree about the same bug.

Sources are cited inline. Every platform rule below is quoted or closely paraphrased from the
platform's own published documentation; the empirical claims are label counts from live judging
repos (method in §7).

---

## 1. The ladder, platform by platform

| Level | Code4rena contest | Code4rena bounty | Immunefi v2.3 (smart contracts) | Sherlock |
|---|---|---|---|---|
| **Critical** | not used in contests | high impact **and** high likelihood, e.g. direct theft of user funds at rest or in motion, permanent freeze, protocol insolvency, governance manipulation | "Direct loss of funds", "Permanent freezing of funds", "Protocol insolvency", unauthorized NFT mint, manipulable RNG | not used in contests; bounty programs use the program page's own table |
| **High (3)** | "Assets can be stolen/lost/compromised directly (or indirectly if there is a valid attack path that does not have hand-wavy hypotheticals)" | high impact, **any** likelihood: theft of unclaimed yield/royalties, temporary freezing of funds or NFTs | "Theft of unclaimed yield", "Temporary freezing of funds", "Temporary freezing NFTs" | a demonstrated loss of funds with a working path; judged per contest, labelled `High` in the judging repo |
| **Medium (2)** | "Assets not at direct risk, but the function of the protocol or its availability could be impacted, or leak value with a hypothetical attack path with stated assumptions, but external requirements" | — (bounties skip Medium) | "Griefing (no profit motive but damage to users or protocol)", "Unbounded gas consumption", "Block stuffing", "Smart contract unable to operate due to lack of token funds" | a real, reachable impact that damages the protocol or users without a clean theft path; labelled `Medium` |
| **Low / QA** | QA bucket = Low risk **plus** Governance/Centralization risk plus admin privileges; "Informational issues … are discouraged" | Low not rewarded as a separate class | "Contract fails to deliver promised returns, but doesn't lose value" | Sherlock's bounty rules draw the line explicitly: **Low** = "you can show real (even if small) harm to the protocol or to someone other than yourself"; **Informational** = "no harm you can show today" |
| **Invalid** | `invalid` label, award zero, counts against signal | OOS list | OOS list | `Invalid` label |

Citations: Code4rena [Severity classifications](https://docs.code4rena.com/competitions/severity-categorization)
and [bounty criteria](https://docs.code4rena.com/bounties/bounty-criteria); Immunefi
[Vulnerability Severity Classification System v2.3](https://immunefi.com/immunefi-vulnerability-severity-classification-system-v2-3);
Sherlock [Criteria for Bug Bounty reports validity](https://docs.sherlock.xyz/bug-bounties/criteria-for-bug-bounty-reports-validity).

Two structural facts shape everything downstream:

- **Code4rena contests have no Critical.** The top bucket is High. A bug you would call Critical
  on Immunefi is High on C4, and the payout difference is real.
- **Code4rena and Sherlock put centralisation and admin-privilege findings in the QA/Low bucket,
  not in Medium.** C4 says so directly: QA "Includes … Governance/Centralization risk (including
  admin privileges)". Immunefi's default OOS list says "Impacts involving centralization risks".
  So a "the owner can rug" finding is worth *something* on C4 (a QA report line), *nothing* on
  Immunefi, and on Sherlock is excluded by the admin-trust assumption unless the protocol
  published a narrower trust assumption.

---

## 2. The arithmetic: severity = cap(impact, likelihood)

Nobody publishes a formula, but every platform applies the same two-input decision, with a
different mapping. The inputs:

**Impact** — what the attacker gets or what breaks. Ordered roughly:
`no-impact < griefing < temp freeze of some funds < temp freeze of all funds < theft of yield < permanent freeze < theft of principal < insolvency/governance takeover`.

**Likelihood** — how much of the path the attacker controls. This is where most disagreements
happen, so grade it explicitly:

| Tier | Meaning | Typical shape |
|---|---|---|
| L1 | any address, one tx, no capital | missing access control on a value-moving function |
| L2 | any address **with** capital/flashloan, still fully controlled | donation/inflation, sandwich, liquidation grief |
| L3 | attacker cannot create the state, but can wait for it and predict it | stale oracle after a jump, illiquid market, paused market resume |
| L4 | requires a privileged role to act, or the victim to make a mistake | owner misconfiguration, phished approval, fat-fingered `recipient` |
| L5 | requires an external system to fail | sequencer downtime, CEX compromise, chain reorg, key leak |

Then apply each platform's mapping:

| | L1 | L2 | L3 | L4 | L5 |
|---|---|---|---|---|---|
| **C4 contest** | High if direct loss, else Med | High if direct loss, else Med | Med (stated assumptions) | QA at most | invalid, or QA if the *code* is wrong |
| **C4 bounty** | Critical if impact is on the Critical list | Critical if attacker controls the circumstances *and* the rest is predictable from public info | High (any likelihood) | OOS if privileged address | OOS |
| **Immunefi** | table value | table value | table value | **one level down**, and "or rejected" | rejected |
| **Sherlock** | High/Med per demonstrated harm | High/Med | Low or Invalid unless harm today | Invalid | Invalid |

The C4 bounty definition of *high likelihood* is the only place a platform spells the testing
rule out, and it is worth memorising because it is the triage question in disguise:

> "the attacker has control over creating the requisite circumstances; *and* requisite
> circumstances not under control of the attacker can be reasonably expected to occur and can be
> predicted or anticipated by the attacker using publicly available information. Exploit
> complexity, sophistication, and expertise are not considered factors."
> — [C4 bounty criteria](https://docs.code4rena.com/bounties/bounty-criteria)

Two consequences people miss:

1. **Sophistication is not a discount.** A 900-line Foundry PoC and a one-liner are the same
   likelihood if both are L1. Judges do not reward you for difficulty, and they do not penalise a
   bug for being easy.
2. **"Attacker can wait" is not high likelihood on C4 bounties.** If the trigger is a market
   condition the attacker cannot cause but can anticipate from public data, that still qualifies —
   but if the attacker cannot even anticipate it, you are at L5 and out.

Immunefi's downgrade rule is the same idea, stated as an adjustment rather than a tier:

> "if the exploit requires elevated privileges or uncommon user interaction, the level of the bug
> may be downgraded to reflect that or rejected."

### Worked examples

**A. Missing `onlyOwner` on a `withdraw()` that pays `msg.sender`.** Impact = theft of principal.
Likelihood = L1. C4: High. Immunefi: Critical. Sherlock: High. The only platform where this can
go wrong is if the function requires a state only the owner can create — then it is L4 and dies
everywhere.

**B. `skim()`-style donation inflates a share price so the next depositor loses 3%.** Impact =
theft of a small slice of principal. Likelihood = L2. C4: High (direct loss, no hypotheticals) if
you can show a profitable path and that the attacker is not just donating to themselves;
Immunefi: Critical; Sherlock: High. But if the loss is dust, C4 caps it: "Loss of dust amounts
(e.g. rounding errors, marginal variations in fees) are QA/Low risk."

**C. Liquidation is not possible while an oracle is stale, so bad debt accrues.** Impact = bad
debt / insolvency risk. Likelihood = L3 (attacker waits for the stale window). C4: Medium —
"assets not at direct risk … or leak value with a hypothetical attack path with stated
assumptions". Immunefi: Medium at best (griefing/unbounded), and it is rejected if you rely on
"incorrect data supplied by third party oracles".

**D. Owner can raise fees to 100% and take all yield.** Impact = theft by a privileged actor.
C4: QA. Immunefi: OOS ("privileged addresses … without additional modifications to the privileges
attributed"). Sherlock: Invalid (admin trust assumption). This is the single most common
wasted-submission shape in the corpus — 148 of 1,272 sampled C4 issues carry `sponsor disputed`,
and a large share of those are exactly this.

**E. Wrong value emitted in an event used by an off-chain indexer that sizes a bridge transfer.**
Impact = mispriced bridge message. C4: judged "based on impacted functionality"; if you cannot
show the downstream consumer, "Failure to demonstrate the broader level impacts above will cap the
severity to Low". Sherlock: "Incorrectly calculated/wrong values in emitted events are not
considered a valid issue". Immunefi: Low ("contract fails to deliver promised returns").

---

## 3. "Funds at risk" vs "funds lost"

The distinction is the load-bearing one, because most Mediums are "at risk" and almost all Highs
are "lost".

- **Funds lost** — value leaves the custody of a user or the protocol and does not come back.
  C4 High: "stolen/lost/compromised". Immunefi Critical: "direct theft of any user funds, whether
  at-rest or in-motion". Sherlock bounty: harm you can show today.
- **Funds at risk** — a path exists, but nothing has moved yet: a share price that *can* be
  manipulated, a liquidation that *can* be blocked, a reentrancy that *can* be reached but needs a
  state you cannot create. C4 Medium covers exactly this ("assets not at direct risk").
- **Funds frozen** — value is still in custody but unreachable. Permanent freeze is Critical (C4
  bounty, Immunefi) or High (C4 contest). Temporary freeze is High on Immunefi's table and
  typically Medium on C4 unless the duration is unbounded.
- **Funds recoverable by admin** — the platform treats this as not-an-impact at all. Sherlock:
  "issues causing only minor user experience issues … such as temporarily inaccessible funds
  recoverable by the admin, are not valid". C4: "Mistakes in code only unblocked through admin
  mistakes should be submitted within a QA Report."

Practical test before you write the impact section: **name the address the value leaves and the
address it arrives at.** If you cannot, you are describing risk, not loss, and you should be
writing a Medium impact statement ("attacker can extract X over N blocks if condition Y holds"),
not a High one.

Two caps that catch people mid-report:

- **Matured vs unmatured yield.** C4: loss of *matured* yield is capital loss (High-eligible);
  "Loss of unmatured yield or yield in motion is capped at Medium severity". Immunefi puts
  "theft of unclaimed yield" at High, not Critical — i.e. *all* yield theft is one level below
  principal theft. If your bug steals yield, you are arguing High on both platforms, never
  Critical.
- **Dust.** C4 caps rounding and marginal fee variations at QA. Do not write a 12-page report
  about 3 wei; write the QA line and move on.

---

## 4. Impact × likelihood as a sentence you can defend

Judges respond to a single sentence that fixes both inputs. Templates that survive:

> "Any address (no privilege, no capital beyond gas) can call `X` in one transaction and receive
> 100% of the market's `asset` balance, which is `Y` at the time of writing (impact L1, ~$Z)."

> "Any address can loan out `W` flash-loaned USDC, push the TWAP over one block, and liquidate
> every position whose health factor is between 1.0 and 1.02, capturing `L` in bonus (impact L2,
> condition L3 — the attacker must wait for a position to enter the band)."

> "The owner can pause the vault permanently, locking all deposits; recovery requires a new
> deployment and migration (impact = temp freeze, likelihood = L4)." → expect QA.

The second example is the honest way to state a conditional Medium: name the band, name why the
attacker cannot create it, and let the judge price the likelihood. Overstating the condition is
the most common cause of a downgrade, and C4 explicitly penalises it: "clearly overinflated
severity" is an insufficient-quality ground, and "Wardens overstating the severity of QA issues
… will have their scores reduced by judges."

---

## 5. Where the platforms genuinely disagree

### 5.1 Griefing with no profit
Immunefi has a named Medium: "Griefing (e.g. no profit motive for an attacker, but damage to the
users or the protocol)". C4 will accept it only if it reaches "function of the protocol or its
availability" (Medium) — a grief that costs the attacker more than it costs the protocol and does
not stop function is QA. Sherlock's bounty rules push it further down: no profit but real harm
today is Low at best. **Same bug, three different prices.** If you are griefing a C4 sponsor, argue
availability, not annoyance.

### 5.2 Temporary freeze
Immunefi High ("Temporary freezing of funds"). C4 contest: usually Medium, because assets are still
in custody and the "loss" is time; only unbounded/undiscoverable freeze reaches High. C4 bounty
treats "Temporary freezing of funds" as High explicitly. **A C4 *contest* is harsher than the C4
*bounty page* on the same impact** — the same sponsor will pay more for the same bug after launch
than during the contest.

### 5.3 Unclaimed yield
Immunefi: High. C4 contest: High is available but you must show the yield is *matured*; unmatured
yield is capped at Medium. Sherlock: harm today → Low/Medium depending on size.

### 5.4 User error / self-harm
- C4: "Findings that require the user to be careless or enter the wrong information … are QA at
  best, and may be judged invalid. Non-privileged users are expected to preview their
  transactions."
- Sherlock: "User input validation to prevent user mistakes is not considered a valid issue";
  and "users accidentally … transferring tokens into the in-scope contracts … is not a valid
  issue … if the user hurts themselves only".
- Immunefi: OOS default includes "un-prompted, in-app user actions that are not part of the normal
  app workflows" (websites/apps table).

All three reach the same answer; only C4 leaves a QA door open for a share of the fee.

### 5.5 Batched QA
C4 forces every Low and centralisation finding into **one** QA report per warden, graded on
thoroughness, with separate `L-` and `C-` numbering. Sherlock and Immunefi have no equivalent;
each issue stands alone. Consequence: on C4, a strong medium finding and a well-written QA report
are separate products, and a QA report with one buried gem outranks a long list of typos.

### 5.6 PoC burden
C4 requires a runnable coded PoC for High/Medium Solidity submissions (exception: signal ≥ 0.4),
and "Submissions will be marked as Insufficient if the PoC is not runnable and working with the
provided test suite." Sherlock's bounty rules require the PoC pasted into the report with the
command and the output. Immunefi's OOS list rejects "theoretical impacts without any proof or
demonstration". The difference is where the proof lives: C4 wants a diff against the audit repo's
own test suite; Sherlock wants the code inline because external links are not considered.

### 5.7 Critical does not exist on C4 contests
A $10M drain is worth "3 (High Risk)" in a C4 contest and "Critical" on Immunefi. If you are
choosing where to send a live bug, this single fact can be worth more than the bug's quality.

---

## 6. Downgrade and upgrade paths

Judges move findings in both directions, and the labels record it. In the sampled C4 data, 38
issues carry `disagree with severity` and 50 carry `upgraded by judge`, against 185 carrying
`downgraded by judge`. What moves a finding:

**Down**
- Impact depends on an actor the platform declares trusted (admin, governance, sequencer).
- Impact depends on a token the program did not commit to support (fee-on-transfer, rebasing,
  proxy-upgradable).
- The claim is a design opinion or a hardening suggestion.
- The PoC does not show the impact, only the mechanism.
- The finding requires a precondition the attacker cannot create (L3 stated as L1).

**Up**
- A warden demonstrates that a "trusted" role can be reached by an untrusted actor (privilege
  escalation, not privilege use).
- A QA-shaped bug is shown to strand or misroute funds without admin action.
- The impact is shown to be irreversible (permanent freeze, burned funds).

If a judge downgrades you during judging, C4 allows post-judging QA (PJQA) to argue; Sherlock
escalates through the SPCC then UMA, with a $1k then ~$15k bond (see
[Dispute Resolution](https://docs.sherlock.xyz/bug-bounties/post-launch-bounty/dispute-resolution)).
Both are covered in `report-craft.md`.

---

## 7. Empirical calibration

Label incidence across the first 200 issues of seven Code4rena `-findings` repos (1,272 issues
total, 2022-08-olympus, 2023-07-tapioca, 2023-10-ethena, 2024-01-salty, 2024-02-ai-arena,
2024-03-taiko, 2024-05-arbitrum-foundation). Issue lists are capped at 200 per repo, so this is a
sample of head-of-queue issues, not a uniform sample of every contest:

| Label | Count | Share |
|---|---|---|
| `unsatisfactory` (quality) | 447 | 35% |
| `QA (Quality Assurance)` | 333 | 26% |
| `2 (Med Risk)` | 497 | 39% |
| `3 (High Risk)` | 232 | 18% |
| `sponsor disputed` | 148 | 12% |
| `G (Gas Optimization)` | 123 | 10% |
| `invalid` | 61 | 5% |
| `duplicate` | 49 | 4% |

Labels overlap (a finding can be Med, disputed, and downgraded), so shares do not sum.

Read it this way:

- **Roughly one in three submissions is judged insufficient quality**, independent of whether the
  bug is real. Quality is a bigger filter than validity.
- **Sponsor disputes happen on ~1 in 8 submissions.** Any warden who files 10 findings should
  expect at least one fight; the corpus in `triage-cases.md` is what those fights look like.
- **`invalid` is rare in the label set** because C4 voids whole issues during pre-sort to
  `unsatisfactory` rather than `invalid`; do not read 5% as the true rejection rate.

---

## 8. One-page decision procedure

1. Name the value that moves and the address it moves from/to. No address, no High.
2. Grade likelihood L1–L5 with the C4 bounty test ("does the attacker control the circumstances,
   and is the rest predictable from public info?").
3. Pick the platform's table, then apply its caps: dust → QA, unmatured yield → ≤Medium,
   admin-recoverable → not a finding, trusted-role-only → QA/OOS.
4. If the result is Medium, write it as a Medium: state the assumption explicitly and price it.
5. If the result is QA, do not file it alone on C4 — it goes in the single QA report, with `C-`
   numbering for governance items.
6. If the platform is Immunefi and the trigger needs a privileged key, stop: it is OOS by default.
