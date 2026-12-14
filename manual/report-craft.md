# Report craft: what makes a finding survive

A finding survives on three separate tests, and it can die on any of them:

1. **Is it real?** (validity — does the code actually do this)
2. **How much is it worth?** (severity — impact and likelihood, see `severity-ladder.md`)
3. **Is it worth reading?** (quality — can a judge confirm it in five minutes)

Code4rena states the third test as plainly as anyone: a submission "may be factually true … but if
it does not add value or if it is not presented in such a way that adds value to a sponsor, it may
be deemed `invalid` and/or `insufficient quality` by a judge. Code4rena runs audit competitions,
not gotcha-hunts."
([Judging criteria](https://docs.code4rena.com/competitions/judging-criteria))

The empirical cost of failing test 3 is large: across 1,272 sampled Code4rena findings, 447 (35%)
carry the `unsatisfactory` quality label — more than the 232 carrying `3 (High Risk)`.

---

## 1. Anatomy that survives

Every platform wants the same six things in slightly different packaging.

| Section | Code4rena | Sherlock | Immunefi |
|---|---|---|---|
| Title | `[H-01]`/`[M-01]` style or descriptive | "the bug and its impact in one line" | "vulnerability classification **and the impact**" |
| Location | "Lines of code" permalinks to the exact commit | contract/file/function + line numbers at the in-scope commit | affected asset/function |
| Root cause | required; missing root cause is grounds for partial credit or invalidation | "why the code behaves this way" | Bug Description → Details |
| Impact | required; must argue the severity bucket | "which severity category on the program page it meets, and why, **with numbers** (funds at risk, duration, who is affected)" | Impact section; "articulate exactly how much economic damage" |
| PoC | runnable, against the audit repo's test suite | runnable, **pasted inline**, with command and output | runnable attack code |
| Fix | "Recommended mitigation" | optional | Recommendation |

Citations: C4 [submission guidelines](https://docs.code4rena.com/competitions/submission-guidelines);
Sherlock [Platform Rules → Report Requirements](https://docs.sherlock.xyz/bug-bounties/post-launch-bounty/platform-rules);
Immunefi [How to Submit Bug Reports That Get Paid](https://immunefi.com/blog/security-guides/how-to-submit-bug-reports-that-get-paid/).

The differences that actually cost people money:

- **Sherlock will not follow a link.** "A report that is only a link, or that leaves required
  sections to an external page, is invalid. Content added or changed outside the submission after
  you submit (an edited gist, for example) isn't considered." Your PoC goes in the report body.
- **Immunefi forbids posting a PoC that only works against mainnet**, and considers testing on
  mainnet or public testnet grounds for a permanent ban. Fork locally.
- **Code4rena wants a diff, not a repo.** "Modify existing test files / Provide the diff … which
  can be applied." A link to your own Foundry repo is not the format.

---

## 2. PoC requirements, platform by platform

### Code4rena
- "A coded, runnable PoC is required for all High/Medium risk submissions to Solidity/EVM audit
  competitions, unless otherwise specified in the audit repo `README`."
- "PoCs must use the test suite provided in the audit repo. Submissions will be marked as
  Insufficient if the PoC is not runnable and working with the provided test suite."
- Exception: optional for wardens with signal ≥ 0.4. Everyone else: write the test.
- If your PoC reverts: "Any PoC that reverts should demonstrate the precise revert error, rather
  than simply reverting and demonstrating the issue." A bare `vm.expectRevert()` with no reason
  string is not proof.
- Non-EVM contests (Solana, Cairo, Move) ship their own harness in the audit repo; the same
  "must run inside the provided suite" rule applies, and the burden of proof does not drop.

### Sherlock
- PoC must be runnable code in the report: "with the command to run it and the output you got",
  against a local fork or test deployment.
- One vulnerability per report; several vulnerabilities must be submitted separately.
- The bar is relevance, not length: "Keep the code snippet limited to the scope of the impact."

### Immunefi
- "The first and most important component of a successful proof of concept (PoC) is that it should
  be runnable exploit code… Not a list of steps… Not pseudocode… Not just the project's smart
  contracts."
- Default OOS list rejects "theoretical impacts without any proof or demonstration".
- Misrepresenting severity or impacts is a rules violation, not a negotiating tactic
  ([Immunefi Rules](https://immunefi.com/rules/)).

### What "runnable" buys you
A judge who can run `forge test --mt test_exploit` in 40 seconds and see
`assertEq(victimBalanceAfter, 0)` will validate the finding in one pass. A judge who has to
reconstruct your scenario from prose will, at best, downgrade for insufficient proof, and at worst
invalidate. This is not laziness — it is triage economics. "Insufficient proof" and "Insufficient quality"
recur constantly as pre-sort reasons in the sampled threads (see `triage-cases.md`, D1, F4, F6).

---

## 3. Writing the impact section

The impact section is where findings are won and lost, because it is where you convert a code
observation into a priced claim. Three rules:

**Rule 1 — name the addresses and the amount.**
Bad: "Users can lose funds."
Good: "Any address can call `Vault.withdraw(0)` to burn `totalShares` without transferring assets,
so the last 12 depositors (≈$412k at current TVL) receive nothing."
Sherlock's own best-practice list: "Be specific and sufficiently descriptive when describing an
issue's impact. Bad: Loss of funds for the user. Good: Loss of funds for users as there is no
access control for the 'withdraw' function."

**Rule 2 — state the precondition, do not hide it.**
Every impact has a "given". Put it in the first sentence, not the last paragraph. Judges price the
precondition (that is the likelihood input); hiding it reads as overstatement and invites a
downgrade. C4 lists "clearly overinflated severity" as an insufficient-quality ground, and
"Wardens overstating the severity of QA issues … will have their scores reduced by judges."

**Rule 3 — do the arithmetic the platform expects.**
- Code4rena: is this "assets stolen/lost/compromised" (High) or "function/availability impacted,
  or value leaked with stated assumptions" (Medium)? Quote the phrase in your own report — judges
  are matching your sentence against their table.
- Sherlock: which bucket on the program page, with numbers for funds at risk, duration, who is
  affected.
- Immunefi: pick the exact impact line from the program page ("Direct theft of any user funds",
  "Temporary freezing of funds", "Griefing…"). Selecting an impact that does not apply is a rules
  violation; selecting the right line is most of the severity argument.

**The impact sentence test.** Write one sentence of the form:
*"`<actor>` can `<action>` under `<precondition>`, causing `<value>` to move from `<victim>` to
`<attacker/nowhere>`, which is `<severity bucket>` because `<platform phrase>`."*
If any slot is empty, you do not yet have a finding — you have a hypothesis.

---

## 4. Handling a disputed finding

Disputes are normal, not personal. `sponsor disputed` appears on about 12% of the sampled C4
findings. The genres are consistent:

- **"By design."** The sponsor says the behaviour is intentional (an escape hatch, a migration
  requirement, a documented escape route). Evidence that wins: docs, comments and NatSpec that
  contradict the claim, or a proof that the design intent cannot be satisfied safely.
- **"Check is elsewhere."** The sponsor points at an upstream modifier or an authorization helper
  your report missed. If they are right, the finding dies; check the call path twice before
  submitting.
- **"Not reachable / unsupported token / trusted role."** The precondition is excluded by scope or
  by platform policy.

### What to do on Code4rena
PJQA replaced the old "escalation" system. Current rules
([Post-judging QA](https://docs.code4rena.com/competitions/judging-criteria/post-judging-qa-pjqa)):
- 48-hour window after preliminary judging; sponsor and certified wardens who submitted at least
  one finding may comment.
- Comment limits scale with `signal`; you may only comment on your own submission unless you hold
  the SR role.
- **QA reports are excluded from PJQA entirely.** If your low/centralisation finding was downgraded
  inside a QA report, there is no appeal — another reason to put a real Medium in its own
  submission and not bury it.
- **No new evidence.** "All evidence should be presented in your original submission." Elaborations
  and tweaked PoCs can affect validity but not quality score.
- One submission per comment; no DMing judges or Discord lobbying (good-citizenship violation).

Practical posture: reply once, with the smallest possible refutation — a line of code, a runnable
test, or a documentation quote. Do not re-argue severity at length; judges respond to a missing
check being present or absent, not to adjectives. If the sponsor's objection is correct, say so and
withdraw; **`withdrawn by judge` and `nullified` are visible labels** and fighting a lost point
costs signal.

### What to do on Sherlock
Bounties have a documented three-tier process
([Dispute Resolution](https://docs.sherlock.xyz/bug-bounties/post-launch-bounty/dispute-resolution)):
1. Sherlock Bounty Judge (core team) decides validity and payout.
2. Escalate to the 7-member Sherlock Protocol Claims Committee for $1k; decision within a week.
3. Escalate to the UMA Optimistic Oracle for ~$15k.
Negotiation with the protocol is allowed only in the Sherlock-moderated channel and must not last
more than 14 days. Bad-faith conduct (badgering, threats) can get you banned, and by submitting you
agree to abide by the outcome.

That price structure tells you what to do: escalate only when the delta at stake is well above the
bond, and only when you have a single decisive artifact.

### What to do on Immunefi
Mediation exists inside the dashboard before payment; disputing after a report is paid or closed is
itself a rules violation (except requesting mediation). Sponsors set severity by program page, so
the argument to make is textual: "this impact is listed on your page as Critical, and here is the
line."

### The three losing moves
1. **Re-submitting the same bug under a new title** after an invalid verdict. On Sherlock a
   duplicate is not rewarded "even if the issue hasn't been fixed"; on C4 duplicates are grouped by
   root cause and fixing the root cause kills all of them at once.
2. **Escalating on severity instead of validity.** Most downgrades are correct applications of the
   platform's own table; you cannot win by insisting the table means something else.
3. **Adding new evidence in a dispute.** C4 explicitly refuses it; it also signals that the
   original report was incomplete.

---

## 5. The fix suggestion that does not weaken the report

A mitigation section is read for two things: does the author understand the root cause, and does
the proposed fix cover all instances of it. C4 counts "Lack or incorrectness of the remediation
steps" among the factors for partial credit, so a bad fix costs you directly.

**Do this:**
- Fix the root cause, at the line where the invariant breaks, and say which invariant it restores:
  "enforce `shares <= balanceOf(user)` before mutating `userShares`, restoring
  `sum(userShares) == totalShares`."
- Cover sibling paths. If the same missing check exists in three functions, say so and fix all
  three; C4 groups by root cause, and a fix that patches one call site invites a "partial"
  classification.
- Keep the fix minimal and idiomatic to the codebase (same modifiers, same error types, same
  ordering conventions).
- If the fix has a cost (extra gas, a new pausing dependency, a migration), say so. Judges notice
  honesty; sponsors notice when your "one-line fix" breaks their integration.

**Do not do this:**
- Do not propose a band-aid that leaves the impact reachable: "add `require(amount > 0)`" on a
  function whose real bug is an unchecked share price.
- Do not propose a fix that implicitly admits the impact is smaller than you claimed ("just add a
  comment/document it" is a QA suggestion, and it will be read as one).
- Do not propose a fix that requires a trusted role you just argued cannot be trusted — it
  contradicts your own threat model.
- Do not include a patch you have not compiled against the in-scope commit. If you paste code, it
  should at least type-check mentally; wrongly-typed fixes are counted as incorrect remediation.

A mitigation section that is precise, complete and cheap to apply is also the strongest argument
that the finding is real: it demonstrates you know exactly which line is wrong.

---

## 6. Six ways good findings die

1. **Mechanism without impact.** "This function is not `nonReentrant`" — and then no path where
   reentrancy moves value. C4: no impact, no severity. Example in the corpus: a reentrancy claim on
   a `nonReentrant` callback, closed invalid by both a peer reviewer and the judge
   ([olympus #492](https://github.com/code-423n4/2022-08-olympus-findings/issues/492)).
2. **Missing the check that exists upstream.** The claim "no authorization on `from`" was refuted
   by pointing at `_allowedBorrow()` in the call path; the judge invalidated it
   ([tapioca #1637](https://github.com/code-423n4/2023-07-tapioca-findings/issues/1637)).
3. **Overstating a design choice.** Centralisation and "owner can do X" claims land in QA on C4 and
   are rejected outright on Immunefi. The corpus has a pure "Centralization Risk" submission marked
   `unsatisfactory: Out of scope` ([salty #993](https://github.com/code-423n4/2024-01-salty-findings/issues/993)).
4. **AI-shaped text with no PoC.** C4 pre-sort explicitly flags "AI generated" as a quality defect on
   top of the format problems, and spam policy allows account suspension.
5. **Wrong severity bucket for the platform.** A Critical-labelled Immunefi bug that is clearly High
   is a rules violation, not a negotiation. On C4, Critical does not exist.
6. **Burying it.** A medium-severity bug pasted as item 7 of a QA report gets QA treatment — and QA
   reports are excluded from PJQA, so the decision is final.

---

## 7. Pre-submission checklist

- [ ] Title states bug **and** impact.
- [ ] Permalink to the exact in-scope commit and line, not `main`.
- [ ] Root cause described as a violated invariant, in one sentence.
- [ ] Impact sentence has actor, precondition, value, destination, platform bucket.
- [ ] Numbers: TVL affected, amount extractable, duration, who is affected.
- [ ] PoC runs inside the contest's own test suite (C4) / is pasted inline with command and output
      (Sherlock) / is runnable attack code against a local fork (Immunefi).
- [ ] Every claim in the report is checked against the sponsor's docs and the code comments — if the
      docs say "by design", address that sentence explicitly.
- [ ] Fix targets the root cause and covers sibling paths.
- [ ] Severity bucket matches the platform's published table, not the vibe of the bug.
- [ ] It is not a known issue: check the audit repo README, prior audit reports, and the program's
      known-issues list (Sherlock treats all three as disqualifying).
