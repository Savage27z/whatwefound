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

## Prove

- [ ] Fork test at a pinned block (`poc/AttackTemplate.t.sol`)
- [ ] Attacker profit asserted **and** that the loss is the protocol's
- [ ] Same sequence run twice (idempotency) and from a second actor (permission)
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
