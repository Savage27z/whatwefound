# OpenHack, second pass: the parts that are not about finding bugs

First pass (`study/2026-12-harness-and-incidents.md`, Part A) covered the machinery that finds
things: `recon.py` maps the app before any model turn, `graph.py` owns the shared state, `swarm.py`
leases intents, `coverage.py` keeps the route × class × identity ledger, `review.py` merges
conservatively, `validate.py` replays with a control. Clone read at `e85cfd1`, 2026-12-19.

This pass is the harness's **second half — the parts that stop it hurting anyone, and the parts that
make its own output trustworthy**. They are the cheapest thing in the whole repository to steal,
because none of them need a model.

## 1. Rules of engagement as code, not prose

`ph4/guardrails.py` refuses commands whose only purpose is destruction, and the docstring states the
asymmetry that makes the trade worth it: *"It errs on the side of running: a refusal costs the tester
a rewrite, a missed payload costs the owner their data."*

Three pattern families, matched anywhere in the command because the command is what carries the
payload: SQL that drops/truncates/alters or terminates backends (`pg_terminate_backend`,
`xp_cmdshell`, `shutdown with nowait`), host commands that stop or wipe a machine (`rm -rf /`,
`shutdown`, `mkfs`, fork bomb), and writes naming the application's own files (`.env`,
`web.config`, webroot paths, dropped `.aspx`/`.php`).

The refusal is not a bare "no": it names the payload and supplies the harmless form of the same
proof — *read rather than change, act on objects you created, demonstrate a file write with a new
file of your own*. A guard that only blocks teaches the tester nothing and gets worked around.

Ported as `tools/guardrail.py` (`check`, `scan`, `selftest`). Our own rules said "break things if you
have to, not availability"; this is that sentence with an exit code.

## 2. Traffic that can be attributed to the engagement

`ph4/marker.py` puts `X-OpenHack-Engagement: <uuid>` on every request the harness sends, from two
places because **the egress proxy cannot see inside an HTTPS tunnel**: the proxy stamps plain-HTTP
requests, and the sandbox configures curl, requests, urllib, sqlmap, jwt_tool, ffuf and playwright
to send it. The one gap it admits is a request built by hand over a raw socket.

Why it matters to us: a target owner who sees unexpected traffic from an authorized test needs to be
able to tell it apart from an attacker's, and we need to be able to tell *which lane* sent a
request when two lanes hit the same host. Attribution is a property of the traffic, not of the
final report.

## 3. A duplicate is narrow, and doubt resolves toward "keep"

`ph4/dedupe.py` defines a duplicate as the same weakness on the same route and method — including
one missing check described through two consequences (profile update reported once as profile
modification, once as password overwrite). It is **not** the same when the route, method, class or
faulty check differs, and *"when unsure, it is not a duplicate"*. The stated reason is a
measurement: merging different flaws lost the most benchmark credit, because one root cause was
credited once while its merged siblings earned nothing.

That is the opposite of the instinct that produces tidy reports. It is also why our corpus is
append-only with one record per root cause: the merge is the destructive edit.

## 4. "Fixed" is a test result, not an absence

`ph4/issues.py` retests known issues mechanically, with no model in the loop: run the stored PoC
plainly (it must show the effect) and with `control` (it must not), then record
reproduced / not reproduced / inconclusive. The reasoning is the sharpest line in the repo for us:

> *A run that merely does not mention an issue proves nothing, because a tester does not cover
> everything every time.*

Applied to our own work: the Ticko withdrawals are **not** "fixed because we stopped looking", and
the GOKA handlers are not "safe because a later sweep returned a different error". An issue moves
only when its PoC flips and the control still holds.

## 5. Severity with a floor code enforces

`ph4/severity.py` exists because a validator "rated unauthenticated account takeover and deleting
any user as high" with no rubric. The rubric is shared with the code scanner so both harnesses grade
alike, and **the minimums only ever raise a rating, never lower one**.

The bucket that matters for us: *critical* includes an unauthenticated attacker or any self-registered
user reading, modifying or deleting other users' data. *Medium* is where "partial data disclosure"
and "business-logic abuse with bounded loss" live. So the honest way to grade our GOKA leaderboard
item is: the impact class is critical-shaped, the exposure is partial, and we should say both rather
than pick the comfortable word. Severity argued from a rubric is a different object from severity
argued from a feeling.

## 6. Source scanning: the parts worth copying

`src/harnesses/code-scanning/` is the other harness — source review rather than live testing.

- `coverage.ts` orders files by **priority**: config and manifests first (0), then
  `auth|middleware|api|routes|controllers|server|services|lib` (1), then everything else (2), then
  tests, docs and fixtures last (3). Batches are capped (32k chars, 6 segments) so attention is not
  diluted. That ordering is the same judgement our `preflight.py` brief makes for routes, expressed
  for files — and it is testable: if the vulnerable file never reached a batch, no amount of model
  quality helps.
- `consolidate.ts` merges candidate findings only when the group is coherent: the primary must be
  validated, no finding may appear in two groups (`conflicts`), and every duplicate must share the
  CWE **or** overlap the same line range. Otherwise the group is dropped and the findings survive
  individually. Merging is guarded, not optimistic.
- `scanner.ts` (568 lines) is the loop that assigns segments, challenges each candidate, and judges
  evidence — the "challenge" step is what makes a source finding worth an operator's time, because
  a candidate with no challenge is a hypothesis with a line number.

## What we took

| Idea | Where it landed |
| --- | --- |
| destructive-payload refusal with a harmless alternative | `tools/guardrail.py`, `AGENTS.md` rules |
| per-lane traffic marker, set at the egress and in every client | `docs/hunt-loop.md` |
| narrow duplicate rule, doubt keeps the finding | corpus append-only rule, `AGENTS.md` |
| "fixed is a test result, not an absence" | `AGENTS.md` evidence rule |
| severity rubric with code-enforced floors | `reports/CORPUS-REPORT.md` grading note |
| source priority ordering before review | `tools/preflight.py brief` and route ordering |

## What we did not take

- The Docker sandbox and egress proxy: we work from one machine with an allowlist in our heads, and
  a proxy is the right place to enforce it, but it is infrastructure we do not have yet.
- The swarm's leasing model: our lanes are subagents with a shared filesystem, so the mailbox is
  the coordination primitive and `mailbox.py` duplicates what messaging already gives us.
- Their benchmark harness: the benchmarks page is the useful artefact, not the code — a benchmark
  that rewards credited root causes is what makes "one finding per root cause" a measurable rule
  rather than a style preference.
