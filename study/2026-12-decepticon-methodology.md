# Decepticon, read for the discipline rather than the hype

`github.com/BitterSecurity/Decepticon` — an autonomous red-team agent: LangGraph orchestrator, a plan
graph, specialist sub-agents, Docker Compose deployment, and a benchmark harness that drives the whole
pipeline against CTF-style challenges. The post that surfaced it leads with **XBOW validation
benchmark 98.08%**, which is author-reported on their own fork of the benchmark suite — treat the number
as a claim about a moving target, and read the audit trail around it instead. Read at `015e7db`.

What is worth taking is not the agent. It is the four methodology skills under
`docs/methodology-skills/` and one idea in `docs/red-team/opplan-dag.md` that our own loop does not have.

## 1. Counterevidence is a required section, not a courtesy

`counterevidence.md` makes the strongest case *against* a finding part of the finding:

- challenge the root cause (could this be a feature? is there a control you did not test? is validation
  present at another layer?)
- challenge the impact (blast radius, unusual preconditions, whether the data is sensitive *here*)
- challenge exploitability (does the PoC work in the real environment, or only locally? does a WAF sit
  in front of it?)
- then record `Counterevidence / Confidence / Confidence Rationale / Severity Change Conditions`

Their calibration for confidence is the part we were doing by feel: **high** = PoC confirmed in the
target environment, impact demonstrated, no mitigating control found; **medium** = PoC works but impact
is theoretical, or a control exists that is bypassable; **low** = behaviour observed but exploitation
unconfirmed.

Applied to us it is uncomfortable in the right way. Our GOKA leaderboard leak is *high* confidence that
names come back unauthenticated and only *medium* that anyone should care — two different claims that a
single "Medium" label hides. Our `sort.field` lead is *low* confidence by this scale and should never be
phrased as a vulnerability.

## 2. A fix is verified by the bypasses, not by the patch

`fix_verification.md` refuses to call something remediated until the original PoC fails **and** adjacent
bypasses fail: vary encoding (URL, double, Unicode normalization), case, whitespace, null bytes,
truncation; test the alternate entry points that share the code path; if the fix is an allowlist, probe
just outside it, and if it is a denylist, use values not on the list. Then check for regression and
classify the fix as *surface* (escaping one field) or *root-cause* (parameterized queries).

This is the same rule as the retest discipline from OpenHack, one level deeper: OpenHack asks whether
the effect is gone, Decepticon asks whether the *class* is gone. A vendor that masks three of four
fields has a surface fix, and the fourth field is the finding.

## 3. Severity anchored to a table, with the common errors named

`severity_calibration.md` gives CVSS-aligned anchors and then a table of **calibration errors**, which is
more useful than the anchors: scoring theoretical RCE without a PoC (over), ignoring chained impact
(under), assuming a WAF blocks an exploit (over-mitigated), "treating all XSS as high" (over), rating
information disclosure critical unless it *directly* enables a critical attack (over).

The one that should discipline our casino/perps reports: **chains are scored by the impact of the final
state, not the sum of the parts**, with complexity increased per additional step. A Medium IDOR plus a
Medium reset-flow weakness is not two Mediums — it is one High account takeover, or it is nothing,
depending on whether the transition actually works.

## 4. The plan is a versioned DAG, and facts can be revoked

`opplan-dag.md` is the single best idea in the repository, and it is about state rather than hacking.

- The orchestrator commits a **complete** graph with stable objective ids and an `expected_revision`.
  The graph rejects duplicate ids, self-edges, cycles, missing fact producers and impossible parent
  ordering. A replan may change pending work and may not rewrite active, completed or cancelled work.
- A specialist can only be handed a *ready leaf objective*: all `blocked_by` completed, one `any_of`
  route satisfied, and every `required_fact_ids` produced with a recorded evidence path.
- Execution status and result are separate. A completed objective records a typed outcome —
  `finding`, `no-finding`, `objective-met`. **Infrastructure errors, inconclusive work and scope
  refusals block the objective; they never become findings.**
- `revoke_plan_fact` records why a fact is disproven and invalidates it, and every dependent objective
  and downstream fact becomes blocked transitively. An objective with another satisfied `any_of` route
  survives. Earlier evidence stays in the log for audit.

The last bullet is the one our corpus lacked. We are append-only, but a record that was wrong could only
be *edited* — which is the thing append-only exists to prevent — or quietly left to mislead the next
audit. The corpus now supports the same move: a record may carry `retracts: [<record-id>]`, and
`corpus.py check` fails when a retraction points at nothing. The retracted record stays; the later
record says why it was wrong. (Our `gauthSave` misread should have been handled this way instead of
being rewritten in place.)

## 5. The benchmark harness: provenance is the product

`benchmark/` drives the full pipeline against a challenge suite and reports per-level and per-tag pass
rates with cost rolled up per challenge. What makes it more than a leaderboard is `RunProvenance`:
`context_mode` (hinted vs **blind**), `source_commit` plus `source_dirty`, benchmark revisions, model
profile and per-role model assignments, artifact hashes, container image digests, config, python version,
platform.

That is an anti-self-deception design. A percentage is only meaningful with the mode it was achieved in
and the exact artefacts that produced it — "98% with hints" and "98% blind" are different claims, and a
dirty tree makes a run unreproducible. Their per-challenge result also records the trace id, token count
and error, so a failed challenge can be audited instead of averaged away.

We do not have challenges to run — but the principle applies to every number we publish about our own
work: state the mode (authenticated vs anonymous), the target revision or deployment, and what was not
covered.

## What we took

| Idea | Where it landed |
| --- | --- |
| counterevidence + confidence + severity-move conditions per finding | `tools/report_check.py` (gate), `AGENTS.md` |
| confidence calibration (high/medium/low anchors) | `tools/report_check.py` docstring, `AGENTS.md` |
| fix verification by adjacent bypass, surface vs root-cause | `AGENTS.md` retest rule |
| severity error table, chains scored by final impact | `study/2026-12-openhack-rules-of-engagement.md` rubric + `AGENTS.md` |
| revocable facts | `retracts` field in the corpus, enforced by `tools/corpus.py check` |
| provenance for published numbers | `reports/CORPUS-REPORT.md` methodology note |

## What we did not take

- The agent itself: our lanes do the same work with the corpus as the plan, and the interesting part of
  an autonomous pentester is the discipline around it, not the autonomy.
- The CTF benchmark providers (XBOW, ExploitBench, Cybench, CyberGym): flags in a container do not
  reward the things a live target rewards — a control, a counterevidence section, and a number that
  survives an independent replay.
- The Rust runtime and desktop app: not relevant to an append-only knowledge base.
