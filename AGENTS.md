# How to hunt with this corpus

Read this before touching a target. It is the whole method, and an agent that follows it will
produce findings that survive triage; one that skips it will re-derive what the corpus already
knows and report hunches.

## What this repo is

A memory of how web3 and web applications actually break: ~2,800 records, each carrying the
attack class, the root cause, the preconditions, the concrete attack steps and the detection
recipe (greps, invariants, questions) that would have caught it. `knowledge/records.jsonl` is
the corpus, `schema/taxonomy.json` is the class list, `schema/vocab.json` is the closed
vocabulary, `docs/app-layer-abuse.md` covers HTTP-layer shapes, `docs/otp-bypass.md` covers
verification-step bypasses, `docs/plugin-shorthand.md` covers the build-time resolution surface, `docs/binary-analysis.md` says which tool answers which question once source runs out, `study/2026-12-openhack-rules-of-engagement.md` covers the parts of a harness that keep it honest,
`docs/hunt-loop.md` describes the loop this repo is built around.

The point is not to read the corpus. The point is to make the corpus decide what you test next.


## Before the first probe: four things that decide the run

The planner tells you which classes to attack. These decide whether the run can honestly end with
"everything was tried" instead of "we ran out of ideas".

**1. Mechanical recon, not guessing.** Enumerate the surface before testing it: read the client
bundle, follow every script, list robots/sitemaps/api descriptions, and write the route inventory to
a file. A tester that guesses paths tries `/api/admin` and never `/api/internal`.

**2. The invariants worth testing.** Mechanism-level study of real losses is distilled in
`schema/invariants.json` — the questions that decide whether a number in the protocol is safe:

```bash
python3 tools/preflight.py brief --protocol-type lending   # or perp, gaming, vault, web, wallet
```

Each invariant names the classes to plan with and the greps to run first. The three that keep paying:
what bounds a number that can go negative, who can move a number that divides, and what proves a
claim that pays once was consumed.

**3. A coverage matrix, filled as you go.** Coverage is (route × attack class × identity). A route
tested anonymously has not been tested as a second user; a route that saw five classes has not seen
the other eleven.

```bash
python3 tools/preflight.py matrix --out run/matrix.json --routes routes.txt
python3 tools/preflight.py mark --matrix run/matrix.json --route "POST /api/claim" \
    --class business_logic --identity user --result denied --note "403 typed"
python3 tools/preflight.py gaps --matrix run/matrix.json --n 20   # attack these next
```

**3b. The build itself is a surface.** When a target's tooling or its plugin configuration is
public, the resolver that turns a shorthand plugin name into a package spec is testable without
touching the target's app at all:

```bash
python3 tools/plugin_shorthand.py --repo ~/src/target   # exits 1 when a bare name is claimable
```

A registry 404 is a candidate, not a finding: the resolver has to be shown fetching that name.

**3c. Rules of engagement are code, not prose.** Anything that could only destroy — SQL that drops or
truncates, a command that stops or wipes a host, a write naming the application's own files — is
refused before it is sent, with the harmless form of the same proof offered instead:

```bash
python3 tools/guardrail.py check 'curl -X POST … -d "id=1; DROP TABLE users"'
python3 tools/guardrail.py scan poc/candidate.py    # exit 1 = do not run this
```

It errs toward running: a refusal costs a rewrite, a missed payload costs the owner their data.

**4. A finding is not a finding until it survives a control.** Every claim needs the request, the
response, and the *control* that shows the secure behaviour differs. Then an independent replay: a
second agent, told nothing but the reproduction steps, must reproduce it from scratch — and a PoC
script must fail on the legitimate path. A claim that cannot survive both is a note, not a finding.

**4b. A finding has a shape, and the shape is checkable.** Request and response, a control that shows
the secure behaviour differs, counterevidence (the strongest case against the finding being real or being
that severe — "none" is not an answer), a confidence with a rationale, and the conditions under which
severity would move:

```bash
python3 tools/report_check.py findings.md     # exit 1 until every finding carries all five
```

Confidence anchors: **high** = PoC confirmed on the target, impact demonstrated, no mitigating control
found; **medium** = PoC works but impact is theoretical, or a control exists that is bypassable;
**low** = behaviour observed, exploitation unconfirmed.

**And "fixed" is a test result, not an absence.** Rerun the stored PoC plainly (it must show the
effect) and with its control (it must not). A run that merely stops mentioning an issue proves
nothing, because a run does not cover everything. Grade severity from the rubric in
`study/2026-12-openhack-rules-of-engagement.md`, never from feel, and let a class floor raise a
rating but never lower it.

**4c. Evidence can be wrong, and the corpus says so out loud.** A record that later turns out to be
mistaken is corrected by a *later* record carrying `retracts: [<record-id>]`; the original stays, and
`corpus.py check` fails when a retraction points at nothing. Editing history is what append-only exists
to prevent.

**4d. Map the whole surface before assigning a lane.** Enumerate by upgrade authority (not by the vendor's docs),
sort by custody, then assign lanes from `docs/engagement-protocol.md`:

```bash
python3 tools/scout.py --dump-dir ~/.capy/work/scout <PROGRAM_ID> [...] --json map.json
```

It prints each program's authority, deploy slot, ELF hash, instruction table with discriminators, PDA seed
literals and every account the program owns with its lamport total. No lane is assigned until that map exists,
because the engagement that skipped this spent six hours testing the five programs the documentation listed while
the program holding the most SOL had no lane at all.

**5. An audit is a set of lanes, not one agent.** The default shape of an engagement is parallel
subagents, each owning a different slice of the same target, each writing its own findings file, with
one agent (the lead) doing the merging and the replay. A single agent working a target serially is the
exception, and needs a reason.

The slice is chosen so the lanes do not collide: the anonymous surface and its authorisation, input
handling and query construction, the money/state machine, the client-side trust boundary, the build
and dependency surface, the third-party integrations. Each lane gets the same briefing (endpoint
model, refusals, evidence rules, what is already known so it does not re-derive a retracted claim),
then works alone. The lead re-verifies every lane claim with a control before it reaches a report —
lanes multiply coverage, they do not multiply truth.

## The loop

```bash
git clone https://github.com/Savage27z/whatwefound && cd whatwefound

# per thesis, not per target
python3 engine/cli.py init --task "<the thesis in words>" --target <target> \
    --protocol-type <lending|dex|vault|gaming|web|...> --chain <ethereum|base|off-chain|...>
python3 engine/cli.py plan --task "<same string>" --top 8      # ranked attack classes
python3 engine/cli.py next --task "<same string>" --n 12       # concrete probes to run
```

`plan` ranks classes by how well their precedents match the thesis vocabulary, then by how
often they occur and how much they cost historically. Different theses produce different
plans — if two theses return the same list, your wording is too generic.

For each class the planner ranks, read its precedents before writing a probe:

```bash
python3 tools/corpus.py show <record-id>     # full record
python3 tools/corpus.py find --class web.idor --year 2024-2026
python3 tools/corpus.py brief web.idor       # shape + questions, even with no precedent
```

The record tells you the exact shape that has paid before. Test that shape, not a guess.

## Recording verdicts

Every thesis ends as one of three things, and each is a real result:

- **confirmed** — reproduced, with the request and response pasted as evidence
- **refuted** — tested and did not hold, with the capture that refutes it
- **blocked** — needs something you do not have (approval, a funded account, a second identity)

```bash
python3 engine/cli.py verify --task "<thesis>" --class <class.id> --title "<finding>" \
    --evidence evidence.txt            # a request/response capture
python3 engine/cli.py refute --task "<thesis>" --class <class.id> --reason "<why not>" \
    --evidence evidence.txt
python3 engine/cli.py report --task "<thesis>"
```

A refutation with its capture is worth more than a confirmed guess. Record them — a lane that
leaves a target "mostly untested" is a lane that will be repeated.

## Evidence discipline

- Paste the raw request line, status and response body for every claim. No "likely", no
  "probably vulnerable", no scanner output standing in for a proof.
- Separate **MEASURED** from **INFERRED** explicitly. A code-read insight is a hypothesis.
- Never claim a run you did not do. If a fork, a payment or a second account was needed and you
  did not have it, say so and mark it blocked.
- Correct yourself in public. If a re-test contradicts an earlier claim, the earlier claim is
  wrong and the record gets fixed, not softened.

## Rules that apply to every engagement

- Follow the target's own program rules to the letter: scope, rate limits, account rules,
  what is out of bounds. Most programs grant safe harbour only to researchers who do.
- Own accounts only. Never read, modify or move another person's data or funds. If you need a
  second identity or a funded balance and the program requires approval, ask them — and record
  the thesis as blocked until you have it.
- No DoS, no floods, no scanning faster than the program allows, no social engineering.
- Live services hold real money. Prefer read-only proof; when a demonstration must move value,
  do it on a fork or on your own funded account and stop as soon as the bug is shown.

## Writing back

New patterns go to `candidates.jsonl` in the corpus schema (see `schema/exploit.schema.json`):
`id`, `kind` (`finding`|`incident`), `title`, `date`, `chain`, `protocol_type`, `attack_class`
from `schema/taxonomy.json`, `impact_class`, `severity`, `root_cause`, `preconditions`,
`attack_steps`, `detection` (`code_signals`, `grep`, `invariants`, `questions`), `references`,
`source`, `confidence`.

**This repository is public.** Target names, domains, endpoints, wallet addresses, credentials
and anything that identifies a live engagement stay out of it. Abstract the shape: what the
code did wrong, why it paid, and how to detect it next time. Private evidence belongs in the
engagement's own report, not here.

Validate before you leave:

```bash
python3 tools/validate.py knowledge/records.jsonl
python3 tools/corpus.py check
python3 bench/run_integrity.py
```

## Pitfalls that have actually bitten

- `--chain` vocabulary is `off-chain` with a hyphen; `--protocol-type web` covers HTTP-layer
  work. A value outside the vocabulary now warns instead of silently planning nothing.
- `plan` needs the *same* `--task` string you passed to `init`.
- `verify`/`refute` need `--evidence` for HTTP findings; the Foundry path only applies on-chain.
- A lane that reports "no findings" without captures has not reported anything.
