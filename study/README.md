# ARTEX, studied: what it is, how good it is, and what a Web3 hunter must do differently

Three reports in this folder, produced by reading the source at `BaaRai/ARTEX` (checked out 2026-12-14,
~2,900 commits, 41k stars) rather than the README. Every claim in them carries a `file:line`.

- [`artex-planner.md`](artex-planner.md) — graph model, planner loop, frontier and concurrency, budget and
  stopping, steering, compaction. 691 lines, 14 documented leaks.
- [`artex-worker.md`](artex-worker.md) — tool inventory from the actual constructors, sandbox and egress
  confinement, the evidence model, the retester, the guard, the report, and a section on where an agent
  can be wrong while verified. 727 lines.
- [`artex-knowledge.md`](artex-knowledge.md) — the knowledge pack, skills, MCP, the self-improvement story,
  and a component scorecard. 205 lines.

## What ARTEX is, in one paragraph

A self-hosted Go engine that runs an autonomous exploration loop against a scoped target. A planner
(a fresh agentic session per wake, no cross-round memory) reads a Postgres graph of
`goal / intent / fact / finding / hint` nodes and dispatches intents via tool calls; workers claim one
intent each inside a hardened Docker container and write facts back; findings are promoted from facts
and bound to captured HTTP traffic through a recording MITM proxy. Concurrency is fenced with claim
leases and heartbeats, budgets are hierarchical when enabled, and a separate reporter agent writes the
deliverable.

## How good it is

**Genuinely good, and better than most agent frameworks in four specific places:**

1. **Sandbox and egress.** Two containers per task — worker on an internal network with a read-only
   rootfs, cap-drop ALL, noexec /tmp, and a dual-homed egress proxy that enforces the task's scope and
   denies RFC1918/metadata unconditionally. A tool that ignores `HTTP_PROXY` does not escape, it
   dead-ends. 808 test files, ~3,317 test functions, real Postgres, `-race`, govulncheck in CI.
2. **Proof-time re-verification.** `prove_goal` re-checks provenance, activity linkage, verbatim
   evidence lines and live bound traffic *at the moment of proof*, and refuses facts of type
   `target_response`. Most frameworks never re-check anything.
3. **The reporter cannot probe.** The report-writing agent has `Bash`, `WebFetch` and `WebSearch`
   stripped, so it can only cite evidence that already exists. That one rule kills a whole class of
   fabricated proofs and costs nothing to copy.
4. **Honest absence.** `not_assessed` / `unverified` / `Unavailable` / `Missing` are kept distinct, a
   failed lookup prints "unknown", and a report crossing an evidence-version boundary is flagged stale.

**And it cannot do what we need, for one structural reason: its evidence standard is a substring test.**
`verified` requires a bound response and every quote ≥8 runes appearing verbatim in a response body.
There is no differential comparison anywhere in the tree. Three consequences, all from the code:

- **`{"jsonrpc":"2.0"` is a 15-rune string present in every RPC response.** A contract finding can reach
  `verified`, POE 4, on one bound `eth_call`. The repository has no Foundry/Anvil/Cast and no web3
  tooling at all — zero hits for solidity, web3, evm, foundry or solana in the whole tree.
- **The retester bypasses the quote check entirely:** a verdict of `reproduced` or `fixed` sets
  `verification_status='verified'` with no quotes and no binding, on a fresh LLM turn judged by prose.
  A finding that stops reproducing is never demoted.
- **Evidence is not scoped to a task.** The capture store is global and `traffic_search` does not filter
  on `exchange.task_id`, so one engagement's traffic can verify another's finding.

On the planning side: there is no `refuted` state, so a negative hypothesis can never settle; three
stalled rounds put the planner in `needs_attention` **without changing task status**, and with the
default `timeout_seconds=0` the result is a task that is `running`, has no planner, no queued work, and
no notification. Dedup is a lexical fingerprint with digits collapsed to `#`, so paraphrase defeats it
and finished directions re-dispatch. Several of the most expensive behavioural rules ("at most 4
intents", "probe at most 3 times", "one re-examination per negative") exist only as prompt text.

## What we do differently — and it is measurable, not rhetorical

| concern | ARTEX | this repo |
|---|---|---|
| proof of a bug | quote ≥8 runes appears in a captured body | **differential execution**: the exploit fails, then the *claimed fix* is applied and it stops. POE 4 is awarded only when the claim is the cause |
| counterfactual | none in the tree | `--against` (a patched twin) and `--localize` (guard-mutation search names the causal function) |
| attribution | POE level is self-declared | a fix that does not stop the exploit returns `patch-does-not-fix` (POE 3): a real defect, reported under the wrong class unless the claim changes |
| domain memory | 1,795 static entries (ATT&CK/WSTG/CWE), 400-char abstracts, reachable only as a lookup tool the planner is not required to call | 2,826 incidents and findings with code-level mechanisms, consumed **at the decision point**: `plan` ranks classes by thesis vocabulary, then recorded frequency and loss for that protocol type |
| negative results | no `refuted` state; goals stay open | `refute` closes a goal with the method and reason, and the report separates *refuted* from *not assessed* from *stalled* |
| dedup | lexical fingerprint, in-flight only | structural intent key (`task|class|kind|probe`) with a unique index; findings merge by root-cause fingerprint |
| attempt cap | prompt text | `attempts` column, intent exhausts at 3 |
| silent stall | task looks `running` with no planner | `stalled()` is a query, and `report` prints it as a hole |
| crypto coverage | zero | 2,826 records, 20-chain, 111 classes, 86 exploits replayed against live forks |

Two things we copy rather than reinvent, because they are right: **the reporter may not probe** (our
`report` verb only reads the store) and **honest absence** (four distinct states, never collapsed).

## The honest gaps on our side

- **No runtime.** `engine/` plans, stores and verifies; it does not hypothesise. There is no worker
  loop and no model call, so today it is a harness that any agent or engine can be plugged into.
- **No sandbox.** ARTEX's isolation is better than anything here, and a fork-based verifier that runs
  arbitrary test code needs it before it runs unattended.
- **No automatic patch synthesis.** The claimed fix is supplied by the reporter. Automating it is where
  a system starts grading its own homework, so it stays manual until there is a held-out check.
- **No measured head-to-head yet.** The claim "better" rests on the evidence ladder and two benchmark
  rounds that showed a corpus-armed agent and a bare agent perform identically on *easy* cases. The
  hard tier exists to make that comparison mean something.
