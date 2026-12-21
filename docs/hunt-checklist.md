# One-page hunt checklist

Print this. It is the short form of `AGENTS.md`.

## Before touching code

- [ ] Program scope read, including **known-issues list** (duplicate insurance)
- [ ] Payout ladder read: crit cap, percent-of-funds cap, KYC, burn fee, no-medium, testnet downgrade
- [ ] Assets named: what leaves the protocol, and to whom
- [ ] Entry points listed: unprivileged first, then role-gated
- [ ] Trust boundaries listed: user→contract, contract→oracle, contract→bridge, contract→keeper/agent
- [ ] **One property paragraph written** (`manual/property-first.md`)

## Load prior knowledge

- [ ] `python3 tools/corpus.py brief <classes your property can break through>`
- [ ] `manual/<protocol-type>.md` — the 12 questions for that shape
- [ ] `manual/attack-trees.md` — traverse from capability you actually have
- [ ] `patterns/<class>.md` — smell list for orientation only

## Hunt

- [ ] Failure modes enumerated as *patterns*, not instances
- [ ] Read the value-moving functions end to end; grep only to fan out
- [ ] For each hypothesis: cheapest way to acquire the capability, priced
- [ ] Every candidate answered with: which invariant breaks, and one line of code that asserts it

## Phases this list keeps forgetting

Phases are a coverage device of their own: a route can pass every check above and still never have been
asked the question its whole *surface* raises. These are the ones other harnesses plan as a phase and we
plan by accident. Each maps to a class we already carry, or to a gap worth naming:

- [ ] **CORS and cookie scope** — `web.authz-confusion` and `web.session-fixation`: which origin can read an
      authenticated response, and does the cookie's domain/path/`SameSite` let it travel? We have no
      `web.cors-misconfig` class yet, which is itself the gap.
- [ ] **Subdomain and dangling-record takeover** — `web.subdomain-takeover`: does every hostname the product
      prints still resolve to something it controls?
- [ ] **Email authentication on the reset domain** — `web.password-reset`: SPF/DKIM/DMARC decide whether the
      reset mail can be spoofed, and the reset flow is the target.
- [ ] **WebSocket and push channels** — `web.idor` and `web.authz-confusion` applied to a socket: a channel
      that pushes account data needs the same authorisation as the HTTP route, and rooms are usually keyed
      by a token that appears in a URL.
- [ ] **CMS and admin surface of the marketing site** — `web.mass-assignment` and `web.file-upload`: the
      admin path nobody scoped because it is "the marketing site".
- [ ] **Hostnames in shipped HTML, JS and PDFs** — `web.subdomain-takeover`: anything printed in a document
      that a third party can claim.
- [ ] **Build and dependency resolution** — `docs/plugin-shorthand.md`: the resolver, not the repository.

## Prove

- [ ] Fork test at a pinned block (`poc/AttackTemplate.t.sol`)
- [ ] Attacker profit asserted **and** that the loss is the protocol's
- [ ] Same sequence run twice (idempotency) and from a second actor (permission)
- [ ] Verifier is a **re-exploit**, not a re-read: an independent pass that re-runs the effect end to end.
      Reading your own write-up and agreeing with it is not verification
- [ ] If it needs a privileged caller — say so, it is a lesser bug

## Grade before writing

- [ ] Try to invalidate: upstream check? capability real? real code path or a hand-copied model?
- [ ] Try to make it worse: stronger adversary, higher impact, a sibling attack
- [ ] Look for the sibling bug — same habit usually produced two
- [ ] In scope? unprivileged? not a known issue? loss bounded and quantified? PoC survives a cold reviewer?

## Report

- [ ] Title = impact via root cause in function
- [ ] Root cause names the variable / check / arithmetic
- [ ] Preconditions each verifiable by the reviewer
- [ ] Numbered attack path matching the PoC exactly
- [ ] Impact quantified in assets, in the program's own severity language
- [ ] Minimal fix, not a lecture
- [ ] Nothing claimed that was not read or run

## After

- [ ] If the mechanism generalises: add a record (`schema/exploit.schema.json`) and run
      `python3 tools/validate.py knowledge/records.jsonl`
