# ARTEX — the reasoning loop (graph, planner, frontier, budget, steering, compaction)

Read from source at commit `HEAD` of `BaaRai/ARTEX` (shallow clone, 2026-12-14). Every claim below
carries a `path:line`. Where behaviour depends on configuration I say which default applies.

**One material caveat up front:** the agent *runtime* (`agentcore` session loop, harness turn caps,
context-window compaction, `llm.Provider`) is **not in this repository**. It is the external module
`github.com/Autumn-27/norma` (`go.mod:6`). ARTEX only wires it (`agent/provider.go:228`,
`agent/planner.go:684-723`, `agent/worker.go:786-830`). For §6 I read the copy present in the local
module cache (`github.com/BaaRai/norma@v0.4.14/compaction/…`), which is a **different version** than
`go.mod` pins (`v0.4.11`); that section is marked accordingly and should be treated as
"mechanism likely, numbers version-dependent". Everything else is verified in-repo.

---

## 1. Graph model

### 1.1 Storage

Four tables, all keyed by `exploration_id` (`db/schema.sql:157-292`):

| table | what it holds |
|---|---|
| `explorations` | one per task: free-text `description`, `goal`, `status ∈ open/achieved/failed`, and `round_no` — a planner-round counter used by cold compaction (`db/schema.sql:157-169`) |
| `exploration_nodes` | the typed node: `kind`, `payload JSONB`, `priority INT`, `state`, `origin`, `owner`, `blocked_reason`, `delete_reason`, `content_version`, `cold_since_round`, claim lease columns (`db/schema.sql:174-213`) |
| `exploration_edges` | `(exploration_id, src_id, rel, dst_id)` PK; `rel` CHECK-constrained; no self edges (`db/schema.sql:259-268`) |
| `exploration_anchors` | `(node_id, asset_id)` — the node↔asset link (`db/schema.sql:287-292`) |

The asset graph (`assets`) is global and shared across tasks; the exploration graph is task-private.
That split is stated in the planner prompt (`agent/planner.go:494`) and visible in the schema: assets
have `task_ids` arrays, nodes hang off one `exploration_id`.

### 1.2 Node kinds and what they actually mean

`kind ∈ {begin, goal, intent, fact, finding, hint, digest}` (`db/schema.sql:188`, constants at
`db/constants.go:4-12`). `state` is kind-specific and CHECK-constrained in two places, because the
constraint was recreated to add `paused`, `deleted`, `superseded` (`db/schema.sql:189-197` and the
recreation block at `:230-251`):

| kind | states | meaning in code |
|---|---|---|
| `begin` | `open` | **deprecated**. `db/constants.go:5` says new tasks seed an *origin fact* instead. Still accepted by the CHECK and still rendered as a legacy parent (`agent/tools.go:598`). |
| `goal` | `open`, `met`, `abandoned` | A deliverable. Payload is `{text, vulnclass?}` (`agent/tools.go:2367-2375`). Produced by the one-shot goal decomposer at task creation (`agent/goals.go:120-236`) or by the main agent at runtime through the same `set_goals` tool (`agent/tools.go:2394-2450`). **There is no `failed`/`exhausted`/`infeasible` goal state.** |
| `intent` | `open`, `running`, `paused`, `done`, `blocked`, `exhausted`, `stopped`, `deleted` | A direction. Payload is free-form: `summary` (required), optional `asset_ids`, `gains`, `consumes`, `not_before` + derived `not_before_unix`, `wait_for_lease`, plus shadow warnings (`agent/tools.go:1456-1477`, normaliser at `db/intent_schedule.go:10-42`). `priority` is 0–10, default 5 (`agent/tools.go:1429-1432`). |
| `fact` | `confirmed`, `dismissed`, `origin` | A worker conclusion, positive or negative. Payload: `summary`, `detail`, `evidence` (must be verbatim tool output lines), `confidence ∈ observed/inferred`, `source ∈ target_response/tool_output/third_party_intel/operator_input/inference`, `provenance`, `provenance_activity_id`, `outcome ∈ verified/negative/blocked/incomplete`, `checkpoint`, `revisit_condition`, `observation_scope`, `asset_ids` (`agent/fact_input.go:44-70`). Subtype tags reuse the fact kind instead of new kinds: `hypothesis`, `capability`, `gate_constant`, `target_fingerprint`, `discovery_coverage` (`db/constants.go:42-60`). |
| `finding` | `confirmed`, `dismissed` | A vulnerability. Distinct from fact because it has a `findings` row with severity, report state, bound traffic and triage status, and the triage status is mirrored into the node payload (`db/findings.go:826-873`). |
| `hint` | `active`, `consumed` | Operator/agent steering text, payload `{text, traffic_refs?, asset_ids anchors}` (`agent/tools.go:2330-2354`). **`consumed` is never written** — there is no code path that transitions a hint (`rg '"consumed"'` finds only the schema). Hints are append-only and permanently re-injected. |
| `digest` | `active`, `superseded` | A compressed fold of cold intents/facts, see §6.3. |

Every intent must anchor on confirmed knowledge: `parent_ids` are validated to be existing
`fact`/`finding` nodes and nothing else, and an intent with no parents is linked to the task's origin
fact (`agent/tools.go:1418-1428`, `:1487-1494`). That is the only structural guarantee in the graph.

`origin` (text) records the writer: `goals`, `planner`, `human`, `orchestrator`, a worker name, or
`seed`. It is load-bearing in exactly one place — the planner's no-progress fingerprint excludes
nodes written by `origin='planner'` so a failing planner cannot re-arm its own circuit breaker
(`db/planner_progress.go:12-27`, `:43-44`).

`content_version` is bumped on state-changing writes (`db/exploration.go:1439`, `:405`) and is part
of the digest change-detection signature (§6.3).

### 1.3 Edge kinds, and what code reads them

`rel ∈ {spawns, derived_from, yields, proves, covers}` (`db/schema.sql:267`). Direction convention:
every edge `From→To` means From is upstream (`agent/coldgraph.go:11-14`).

| rel | written by | read by (real behaviour) |
|---|---|---|
| `spawns` | origin fact → goal (`agent/tools.go:2385`, `server/goals.go:459`, `server/goals_api.go:97`) | folded into "parents" alongside `derived_from` when rendering lineage (`agent/tools.go:596-604`, `:965`). Otherwise inert. |
| `derived_from` | parent fact/finding (or origin) → new intent (`agent/tools.go:1484-1494`); also provenance→capability (`agent/capability.go:162`), origin→dreamer node (`db/dreamer_background.go:194`) | (a) duplicate detection's "shared upstream parent" test (`agent/duplicate_intent.go:147-150`, `:107`); (b) lineage rendering in `graph_overview` (`agent/tools.go:593-604`); (c) the cold/hot reachability walk (`agent/coldgraph.go:106-133`). |
| `yields` | intent → fact (`agent/tools.go:2238`), intent → finding (`db/finding_traffic.go:438`), origin → fingerprint fact (`server/target_fingerprint.go:304`), intent → gate_constant fact (`agent/gate_constant.go:773`), intent → coverage artifact (`agent/discovery_gate.go:256`) | (a) trigger text "new fact ids produced by this intent" (`agent/planner.go:316-318`, `:328-338`); (b) `FactOnlyIntents` — finished intents that produced facts and no finding (`db/exploration.go:1272-1306`), surfaced as a coercion block every round (`agent/planner.go:441-466`); (c) finding→intent lineage (`db/exploration.go:1244-1272`). |
| `proves` | evidence → goal, inside `prove_goal` (`agent/tools.go:1763`) | **goal invalidation**: when a finding's triage flips to a goal-invalidating status, `reopenGoalsProvedByNodeTx` re-opens any goal whose *only remaining* proof is that node (`db/notification.go:586-624`, called from `db/findings.go:858`). |
| `covers` | digest → member (`db/digest.go:161`, rewritten on merge at `:199`, `:240`) | the "which nodes are folded" lookup (`db/digest.go:172-178`); cold-graph construction deliberately excludes it so it cannot distort causality (`agent/coldgraph.go:67-69`); overview hiding (`agent/tools.go:610-619`). |

There is no edge type from intent to asset: asset linkage is `exploration_anchors` plus the
`asset_ids` payload key, and both are mirrored into each other at creation (`agent/tools.go:1460-1462`
plus `AddIntent(payload, priority, anchors, …)` at `:1478`).

---

## 2. Planner

### 2.1 What wakes it

The planner is not a loop over goals; it is a debounced event consumer plus a heartbeat
(`server/engine.go:1082-1297`):

- **Edge**: `t.Notify()` / `NotifyDone(intentID)` / `NotifyFinding` / `NotifyGoal` / `NotifyHint` /
  `NotifyGoalDeleted|Edited|Waived` queue a trigger event and signal the channel
  (`server/manager.go:2353-2460`). A worker that finishes fires `NotifyDone` after settling
  (`server/engine.go:1848`).
- **Heartbeat**: `plan_heartbeat_seconds`, floored at 600 s (`db/tasks.go:106`, `server/engine.go:1033-1037`).
- **Recovery**: `planner_progress.next_check_at` from a previous failed round
  (`server/engine.go:1092-1113`, `:1290-1291`).

Each wake is debounced 800 ms and coalesces the burst (`server/engine.go:568`, `:1116-1129`).

Before an LLM call, a chain of pure-Go gates runs: paused / deleting / terminal / settling
(`:1134-1150`); the **goalless branch** (`:1155-1184`); budget (`:1187-1190`); `PlanningAllowed`
(`:1191-1198`); quiet mode (`:1205-1209`).

### 2.2 The round is a fresh agentic session, not a prompt→JSON call

`planner.Plan` → `planOnce` → `captureRun(ctx, opts, input, …)`, which calls `newSession(opts)` —
**a brand-new conversation every round** (`agent/capture.go:29-33`, `agent/planner.go:765`). Session
id is `exp<id>-planner` (`agent/planner.go:731`); a transcript file may persist (`:733-735`) but is
never reloaded into the next round. So the planner's working memory between rounds is exactly:

1. the exploration graph in Postgres,
2. a per-task in-process `TodoStore` (`agent/planner.go:62-64`, `:133-142`, passed as `opts.Todos` at
   `:711`, rendered into the prompt at `:156-171`).

**System prompt** = DB-editable body rendered from `plannerDefaultTmpl` (`agent/planner.go:482-536`,
rendered at `:538-541`) + untrusted-data rules + artifact spec + noise-profile block, then the
operation-constraint block if enabled (`:666-670`) and the RSI lessons block (`:672-674`).

**User message** = `lead` + `situational` + planner todos + code-owned goal anchor + run contract
(`agent/planner.go:758-763`, `plannerRoundInput` at `:182-185`). `situational` is:
envelope intro + `[the actual changes that triggered this round]` + a **pre-fetched
`graph_overview` snapshot** + the "proved but not registered" block
(`agent/planner.go:470-476`, `:644`). The goal anchor is deliberately last so the operator's goal is
the final thing read (`:187-203`).

The `lead` depends on why the round fired: with triggers it points at the trigger block; without, it
says "scheduled patrol" and — if there is *also* no runnable/running intent — it escalates to
"exploration has stalled", which is the behaviour-forcing variant (`agent/planner.go:747-757`).

### 2.3 How intents are generated and validated

Intents are **tool calls**, not parsed JSON. `add_intent` takes either a batch `intents[]` or a single
top-level item (`agent/tools.go:1498-1526`). Validation is a code chain in `addOneIntent`
(`agent/tools.go:1400-1495`), in this order:

1. non-empty `summary` (`:1401-1403`);
2. closed-hypothesis guard — a variant of a closed hypothesis is refused unless `new_evidence` **and**
   `reopen_reason` are both present (`:1404-1406`, logic in `agent/hypothesis.go:43-140`);
3. active mutation lease on a host the summary looks like it mutates (`:1407-1409`,
   `agent/task_brief.go:249-273`);
4. `gate_constant` guard (`:1410-1413`, shadow vs strict in `agent/gate_constant.go`);
5. capability check (`gains`/`consumes` against held/closed sets) (`:1414-1417`, `agent/capability.go:202`);
6. every `parent_id` must exist and be `fact`/`finding` (`:1418-1428`);
7. default priority 5 (`:1429-1432`);
8. asset interception rules — if any bound asset is scope-blocked the whole intent is refused
   (`:1436-1449`);
9. duplicate dispatch check (`:1450-1455`);
10. insert `state=open`, then link `derived_from` edges (`:1478-1494`).

Failure is per-item: a batch returns `ids[i]=0` plus an `errors` map, and the round continues
(`:1528-1562`). The planner's own tool-error capture reads those `errors` back into its retry context
(`agent/planner.go:764-772`).

**Deduplication** is the weakest link and worth stating precisely. The fingerprint is
`normalizeDirection(summary)`: lowercase, collapse whitespace, and **replace every run of digits with
a single `#`** (`agent/tools.go:27-42`). Two intents are duplicates iff the fingerprints are equal
**and** one of: they share any asset id, they share any `derived_from` parent, or *both* bind no
assets (`agent/duplicate_intent.go:80-115`). Only in-flight states count — `open`, `running`,
`paused` (`:15-22`). A store read failure logs and **fails open** (`:129-133`). Consequently:
paraphrase defeats it ("probe the transfer endpoint" vs "probe the transfer route"), a re-dispatch of
a *finished* direction is never blocked by it, and an intent that binds a different asset is never a
duplicate even with byte-identical wording.

The prompt asks for at most 4 intents per round (`agent/planner.go:531`). **No code enforces that
cap** — grep for a limit on `len(items)` finds nothing; the only real ceiling is the turn budget.

### 2.4 How it decides a goal is met — or not

Completion is **not** a planner judgement. It is `prove_goal` (a tool) plus a programmatic
all-goals check:

`prove_goal(goal_id, evidence_id, reason)` (`agent/tools.go:1626-1792`) refuses unless all of:

- goal is this task's goal and not `abandoned` (`:1644-1652`);
- evidence is a *this-task* `fact` or `finding` (`:1653-1657`);
- for a fact: `provenance ∈ {recorded, operator}` and `source` must match provenance
  (`tool_output`↔`recorded`, `operator_input`↔`operator`) (`:1665-1705`);
- `confidence == "observed"` (`:1682-1688`);
- `source != "target_response"` — a target-controlled fact can never prove anything (`:1691-1695`);
- `provenance_activity_id` must resolve to a matching recorded activity of this task (`:1706-1716`);
- for `tool_output`: **every evidence line must appear verbatim in that tool result**
  (`:1717-1730`, `db/exploration.go:1953-2006`, line splitter at `agent/tools.go:2070`);
- for `operator_input`: the summary must be a normalised substring of the quoted operator text
  (`:1735-1743`);
- for a finding: triage status must not be false_positive/duplicate/ignored (`:1745-1750`) and
  `VerifyFindingProofForNode` must find at least one bound `traffic_ref` whose host matches the
  finding's asset and whose source traffic id still exists in the live capture store
  (`:1754-1762`, `db/finding_traffic.go:537-…`);
- capability facts must be verified (`:1661-1664`).

On success it writes `proves` and `state=met`, then re-reads *all* goals: if every goal is
`met`/`abandoned`, it sets `ToolSet.GoalMet` and the task completes (`agent/tools.go:1763-1789`). The
engine turns that into `status=done` and cancels running workers immediately
(`server/engine.go:1253-1262`). `goal_met` exists only as a no-goal-node escape hatch and refuses
while any goal is open (`agent/tools.go:1795-1832`).

"Exhausted" has no goal-level analogue. A goal that turns out to be unprovable stays `open`; the only
exits are operator waiver (`db/exploration.go:386-416`, `state='abandoned'` with the reason merged
into the payload) or the clock. Route-level exhaustion claims ("this space is dead") are gated
separately: `isRouteExhaustionClaim` + `missingDiscoveryCoverageErrorForClaim` force a 5-part
coverage artifact before such a claim is accepted (`agent/tools.go:1803-1807`).

### 2.5 What keeps it from re-testing the same thing forever

Four independent mechanisms, none of them a structural test ledger:

1. **Prompt rules** — a long behavioural spec inside `plannerDefaultTmpl` (`agent/planner.go:482-536`):
   don't re-emit an existing direction (`:510-515`), at most one re-examination of a negative
   direction (`:496`), "depth over coverage" (`:516`), route diversity (`:517`), serial chains
   dispatched step-by-step via `TodoWrite` (`:529`).
2. **Duplicate refusal at insert time** (§2.3) — narrow, as described.
3. **Stagnation surfacing (#99)** — if ≥3 finished intents share a normalised summary and no finding
   was created after the first of them, a `stagnation_warning` with an explicit instruction enters
   `graph_overview` alongside the data (`agent/tools.go:44-108`, emitted at `:676-681`).
4. **`gate_constant` / sweep detection** — repeated constant responses across distinct inputs produce
   a fact that forbids further sweeping on that route, enforced at intent creation in strict mode
   (`agent/gate_constant.go:32-35`, `:892`).

### 2.6 Round acceptance: the "you must do something" check

After a round returns, `checkPlanningProgress` re-snapshots the graph
(`agent/planner_progress.go:212-250`). The round is acceptable if it left ready/running work, raised
`done` count, or registered a validated wait. Otherwise it returns `PlanningNoProgressError`; `Plan`
retries **once** with a `planning_recovery` trigger appended, then persists `stalled` or
`needs_attention` (`agent/planner_progress.go:132-156`, `:177-208`).

A wait is `report_planning_wait(prerequisite_ids, reason)` and is validated against real nodes:
a paused intent, a blocked intent with a non-empty reason, a scheduled open intent whose
`not_before_unix` equals its RFC3339 `not_before` and lies in the future, or a blocked fact with both
`revisit_condition` and `evidence` (`db/planner_progress.go:173-223`). The default next check is
now + 10 min (`:177`).

---

## 3. Frontier and concurrency

### 3.1 Ordering

```sql
SELECT … FROM exploration_nodes
WHERE exploration_id=$1 AND kind='intent' AND state='open' AND <ready>
ORDER BY priority DESC, id ASC LIMIT $2
```
`db/exploration.go:1309-1321` (inspection) and `db/intent_schedule.go:46-58` (claim path — filtered
*before* `LIMIT` so a delayed high-priority intent cannot starve the queue, comment at
`:44-45`). "Ready" is `not_before_unix <= now()`; malformed schedules are unclaimable rather than
early (`db/intent_schedule.go:38-42`). Backed by a partial index
`(exploration_id, priority DESC) WHERE kind='intent' AND state='open'` (`db/schema.sql:253-254`).

Priority is **set once at creation and never changed afterwards** — no decay, no aging, no boost.
`rg 'SET priority'` finds only LLM-profile and intercept-rule tables. Ordering within a priority band
is ascending id, i.e. roughly FIFO.

### 3.2 Claiming

`claimNext` reads the top 20 ready intents and tries to claim them in order until one wins
(`server/engine.go:1933-1941`). The claim is one conditional `UPDATE`:

```sql
UPDATE exploration_nodes SET state='running', owner=$1, unclaim_token=$4, last_heartbeat_at=now()
WHERE id=$2 AND exploration_id=$3 AND kind='intent' AND state='open' AND <ready>
```
(`db/exploration.go:1379-1393`). `unclaim_token` is 128 random bits (`:40-47`). Exactly one worker
wins; the others move to the next candidate.

Liveness: the worker renews every 15 s (`db/exploration.go:36-38`) with a fenced
`UPDATE … WHERE state='running' AND unclaim_token=$3` (`:1419-1429`). TTL is 90 s — six intervals, so
a live worker only loses its claim after five consecutive missed heartbeats
(`db/exploration.go:28-34`). On a rejected heartbeat the run is cancelled with `AbortWorkClaimLost`
and its result is discarded (`server/engine.go:1340-1364`, `:1677-1680`). A per-task sweep loop returns
expired claims to `open` every 15 s, and releases their coverage cells
(`server/engine.go:1312-1332`, `db/exploration.go:453-469`). Startup also resets leftovers
(same `ResetRunningIntents`).

Settlement is fenced the same way: `SettleIntentClaim` writes only while the token matches, and
distinguishes "claim lost" from "state changed concurrently" (`db/exploration.go:1436-1471`).

### 3.3 What stops two workers colliding on one asset

Nothing at the asset level. Concretely:

- Two intents that bind the same asset but have different summaries both get created and both get
  claimed — by design ("read-only calls remain parallel", `intercept/stateful_guard.go:112-113`).
- **Mutation lease** (the real guard): per `(task, host)`, in-memory, one holder intent at a time
  (`intercept/stateful_guard.go:104-110`, acquire at `:248-300`). A mutating HTTP call is refused
  unless (a) a read-only baseline GET for that host completed, and (b) the lease is acquired or
  already held by this intent (`intercept/stateful_guard.go:670-696`). TTL is 900 s of heartbeat
  inactivity, deliberately 300 s above the longest legitimate tool timeout (`:20-31`). Conflict text
  names the holder and tells the worker to `lease_status` / `wait_for_lease` / `report blocked`
  (`:688-692`).
- Mutating-ness is **classified by regex over the command text** — curl `-X/-d/-F/-T/--json`, wget
  `--post-data`, `http.Post`, `method: "POST"`, etc. (`intercept/stateful_guard.go:571-620`,
  `ClassifyHTTPAction` at `:614-667`). Anything that does not match the patterns is treated as
  read-only.
- Planner-side, `add_intent` refuses a *summary that looks mutating* on a leased host unless
  `wait_for_lease: true`; "looks mutating" is a keyword regex (`post|put|patch|delete|mutate|upload|
  deploy|create|update|…`, `agent/task_brief.go:199-203`, check at `:249-273`).
- Coverage mode additionally flips matching `coverage_frontier` cells to `running` for the duration of
  the intent (`db/coverage_frontier.go:629-662`, engine wiring at `server/engine.go:1586-1595`) — this
  is bookkeeping for the coverage ledger, not an exclusion lock; another intent can still be created
  over the same cell.

Everything above is **in-process state**: `StatefulTargetGuard` is a `map` guarded by a mutex created
per engine (`intercept/stateful_guard.go:104-117`, `server/engine.go:1943-1951`). Restart, or a
second server process, loses or duplicates it.

---

## 4. Budget and stopping

### 4.1 Three separate budgets, all off by default

- **Token/turn budgets** come only from env: `ARTEX_TASK_BUDGET_{TOKENS,TURNS}` and
  `ARTEX_INTENT_BUDGET_{TOKENS,TURNS}`, unset/0 = `Unlimited` (`agent/budget.go:26-27`, `:93-102`).
  `NewBudgetLedger` returns `nil` when all four are unset (`:118-123`), and `nil` means every budget
  code path is a no-op. Compose passes empty defaults (`docker-compose.yml:97-100`), and the README
  says so plainly ("off by default", `README.md:739-742`).
- **Wall clock** is `tasks.timeout_seconds`, and `0` means *no time limit* (`db/tasks.go:46`). The
  deadline is stamped on the first real run, not at creation (`server/engine_timeout.go:132-149`), and
  pause time is credited back (`:189-233`).
- **Per-run** caps are `agents.run_seconds` (default 1200 s for planner and worker, `db/db.go:302`,
  `db/config.go:547`) and `agents.max_turns` (0 = unlimited, `db/config.go:528`). The planner's
  `MaxDuration` is `min(own run_seconds, time to task deadline)` (`agent/taskclock.go:99-118`,
  applied at `agent/planner.go:678-682`).

So the honest statement of the default posture: **a task with `timeout_seconds=0` and no env budgets
has no cost ceiling at all** beyond per-round/prompt `run_seconds` and per-run turn counts, and can
re-plan forever. `README.md:32`'s "every autonomous action passes through … budgets" is true only in
the sense that the plumbing exists.

### 4.2 When budgets are set: the hierarchy

Levels are task → intent (one worker run) → planner round, each child clamped by the parent's
remaining budget above a reserve (`agent/budget.go:17-24`, `:60-64`). The reserve is
`max(5 % of task, 20 000 tokens / 2 turns)` and is the wrap-up's allowance (`:29-38`, `:79-87`).
Dispatch needs `remaining >= estimate`, where the estimate is the task's own observed average once at
least one run finished, otherwise defaults of 50 000 tokens / 10 turns per worker and 10 000 / 2 per
planner round (`:164-177`). A planner round additionally requires the worker estimate to still fit
after paying for itself (`:180-184`). `HardExhausted` (spend beyond budget *plus* reserve) blocks all
further provider calls inside a wrapper around the provider (`agent/planner_progress.go:45-77`) and
skips the final judgement round entirely (`server/engine_timeout.go:276-285`).

On crossing the reserve, `budgetStop` enters the settle sequence with `budget=true`
(`server/engine_budget.go:58-77`). The settle sequence is ordered and shared with timeouts
(`server/engine_timeout.go:238-324`):

1. mark settling (blocks new claims, drops normal planner notifies: `server/engine.go:1148-1150`,
   `:1389-1394`);
2. drain in-flight operations, hard-cancel after 90 s (`:21-22`, `:260-271`);
3. **one** final planner round with wrap-up words, `Final=true`, where the tools that could revive the
   task (`add_intent`, `set_goals`, `set_constraints`, scope tools, Bash, WebFetch, Write/Edit) are
   refused (`agent/budget.go:371-389`, wired at `:453-464`);
4. guarded terminal status: `done` if the final round proved the goals, else `timeout`; budget runs
   additionally stamp `end_reason='budget'` (`server/engine_timeout.go:291-315`).

A worker whose budget is exhausted mid-run has every tool but the write-back set refused with an
instruction to dump what it knows and stop (`agent/budget.go:362-396`), and its `MaxTurns` is clamped
to the remaining turns (`:512-525`).

### 4.3 Loop breakers inside a run

- **Poll loop**: the same read-only call (`Bash`/`WebFetch GET`) returning a byte-identical body
  (after stripping untrusted fences) ≥3 times *interleaved with a sleep* raises
  `ErrPollLoopDetected` (`agent/antipoll.go:16-109`). In turbo mode the intent settles `exhausted`;
  otherwise it is paused and an `OPERATOR INPUT REQUESTED` activity is posted
  (`server/engine.go:1707-1731`, `:1953-1969`).
- **Failure loop**: same tool + same input + same error 3× raises `ErrFailLoopDetected`
  (`agent/failloop.go:17-30`, `:50-60`), same two resolutions (`server/engine.go:1732-1771`).
- **Value sweep / constant gate**: N distinct inputs with identical responses (`gateConstantDefaultN=5`)
  raises `ErrSweepLoopDetected` (`agent/gate_constant.go:32-35`), same two resolutions
  (`server/engine.go:1681-1706`).
- **Idle turns**: a thinking-only turn gets a nudge appended, capped per intent
  (`server/engine.go:701-760`).

### 4.4 The actual termination guarantee

There is no unconditional termination. A task reaches a terminal status only via:

| path | condition | reference |
|---|---|---|
| `done` | every goal `met` or `abandoned`, after a `prove_goal` | `agent/tools.go:1763-1789` → `server/engine.go:1253-1262` |
| `done` (goalless) | no open goal **and** no open/running intent, decided in pure Go without an LLM call | `server/engine.go:1155-1184` |
| `timeout` / `done` | the deadline coordinator fired, after draining and one final round | `server/engine_timeout.go:193-233`, `:291-315` |
| `timeout` (+`end_reason=budget`) | run budget exhausted | `server/engine_budget.go:71-76` |
| nothing | planner stuck: `planner_progress.state='needs_attention'` stops all future rounds, **but no status changes** | `db/planner_progress.go:93`, `:111`, `:151-167`; gate at `server/engine.go:1191-1198` |

The last row matters: `needs_attention` is surfaced only as a DTO field for the UI
(`server/dto.go:73-77`); the task row stays non-terminal (`running`), the worker loops keep polling an
empty frontier, and the only ways out are operator resume (`Engine.ResumePlanning`,
`server/engine.go:478-499`) or delete. Circuit sizes: 3 consecutive failed cycles on an unchanged
input fingerprint (`MaxPlanningFailures`, `db/planner_progress.go:136`), with retry backoff
30 s → 5 min → 30 min for provider/storage errors (`:140-149`). "Unchanged input" is an md5 over
node id/kind/state/payload/blocked_reason (excluding planner-authored open nodes) plus goal text,
constraints, credentials, manual scope rows, and asset/link counts (`db/planner_progress.go:36-54`).

---

## 5. Steering / hints

Mechanically, steering in ARTEX is **prompt-insertion plus wake-up**, never graph mutation of work
already queued.

- **Hints.** `add_hint` writes a `hint` node with `origin` = writer (`agent/tools.go:2330-2354`, batched wrapper at `:2545-2604`),
  then fires one batched `NotifyHint` (`:2578-2590`; `server/manager.go:2404-2412`). The planner sees
  them twice: as a `[the actual changes …]` line naming who wrote it (`agent/planner.go:281-292`,
  author naming at `:246-257`), and permanently via `graph_overview.hints` (up to 50, every round,
  `agent/tools.go:538-554`). Operator hints render **outside** the untrusted-data envelope; agent
  hints render inside it (`agent/data_envelope.go:126-151`) — a deliberate trust split.
- **Facts.** A finished intent produces a `done` trigger carrying the intent summary and the last
  `result`/`text` activity truncated to 800 runes, plus the ids of facts it yielded
  (`agent/planner.go:313-318`, `:369-400`). The planner is expected to re-read a fact's evidence
  before trusting a negative conclusion (`agent/planner.go:496`).
- **Goals.** add/edit/delete/waive each generate a trigger naming the change
  (`server/manager.go:2388-2460`); a waiver additionally tells the planner "settled without verified
  evidence — do not dispatch for it" (`agent/planner.go:297-298`).
- **Mid-run steering.** `steer_work(intent_id, msg)` queues a message; before the worker's next tool
  call the hook **blocks the call** and hands the message back to the model with
  "this takes precedence" (`server/engine.go:669-683`, `:756-770`). `kill_work` cancels the run's
  context, and the intent settles `stopped` (`server/engine.go:1809-1817`).

What is **not** there: no hint or fact changes `exploration_nodes.priority`, reorders the frontier,
or marks anything as already-covered. A hint cannot accelerate a specific queued intent — it can only
cause the planner to add another one (with whatever priority *it* picks) or `steer_work` a running
one.

One interaction worth flagging: quiet mode is on by default (`db/tasks.go:536`,
`COALESCE(plan_quiet_mode,true)`). For an **edge** wake it skips the round entirely — and drains the
queued triggers — when the open-goal fingerprint is unchanged **and** any runnable/running intent
exists (`server/engine.go:1054-1064`, `:1205-1209`). So a hint arriving while a worker is busy is
recorded in the graph but its trigger text is discarded; the planner will not react until the next
round that actually runs (worker completion of unrelated work also gets skipped) or the 10-minute
heartbeat.

---

## 6. Compaction — three different things under one word

### 6.1 The planner's cross-round memory is not a conversation

Each round constructs a new session (§2.2), so there is no accumulating planner conversation to
compact. Cross-round state is the graph + `TodoStore` + (optionally) the persisted transcript that is
never reloaded. That is the real answer to "how does it keep long runs inside a context window" at the
planner level: it doesn't grow, it re-reads a bounded snapshot each round.

The snapshot is bounded by hard caps, all in `graphOverviewDataFor` (`agent/tools.go:580-…`):

| field | cap | line |
|---|---|---|
| `open_intents` | 30 (real total in `frontier_open`) | `:620-622`, `:656-661` |
| all intents scanned | 300 | `:623` |
| `recent_done_intents` | 12 (total in `done_intents_total`) | `:744-748` |
| `paused_intents` | 100 with total | `:640-647` |
| `recent_facts` | 20 (list capped at 1000 loaded) | `:713-722`, `:667` |
| `finding_list` | 10 (list capped at 1000) | `:690-707`, `:666` |
| hints | 50 | `agent/tools.go:541` |
| edges loaded | 5000 | `:592` |
| `cold_digests` | 15 bodies + bare ids for the rest | `:750-757` |

Note the caps bound the *rendered* text, not the queries: every round issues
`ListByKind(fact, 1000)`, `ListByKind(finding, 1000)`, `Edges(5000)`, `ListByKind(intent, 300)`.

### 6.2 In-run context compaction (dependency, not this repo)

`agent/provider.go:228-233` sets only `compaction.Config{ContextWindow: windowTokens}`;
`agent/planner.go:709` and `agent/worker.go:819` pass it to the runtime. The mechanisms live in
`norma/compaction` (read from the cached `BaaRai/norma@v0.4.14`; `go.mod:6` pins `Autumn-27/norma
v0.4.11`, so treat the numbers as indicative):

- **MicroCompact** clears stale compactable tool-result bodies (Read/Bash/Grep/Glob/WebFetch/WebSearch/
  Edit/Write), keeping the most recent 5, at 60 % of the effective window
  (`compaction/compaction.go:113`, `:249-…`, tool list at `:64-72`).
- **AutoCompact** summarizes the head behind a boundary at `effectiveWindow - buffer` or predictively
  if the next turn would overflow (`:112`, `:117-119`, `:295-340`); summary reservation is
  `min(maxOutput, 20 000)` (`:92-99`), buffer 13 000 / 30 000 / 50 000 by window tier (`:102-111`),
  last 8 messages always kept (`:41-46`). It is **non-destructive**: the full history stays in the
  array, only the API view is bounded (`:8-11`).
- **Reactive** retries once on a 413 (`:200-207`). After 3 consecutive summary failures it trips and
  stops trying (`:57`, `:300-310`).

ARTEX's own contribution here is placement, and it is deliberate: the *worker's intent* goes in the
**system** prompt so it can never be compacted away, while the situation overview goes in the first
user message because it tolerates being summarized (`agent/worker.go:695-731`). The planner does the
opposite — static body in system, volatile situation in user — explicitly to keep the system prompt
stable for caching (`agent/planner.go:636-641`).

There is an experimental alternative compressor, `noa`, toggled per profile
(`agent/planner.go:88-99`, `:736-738`; `agent/noa_budget.go`).

### 6.3 Graph compaction (cold digests) — the interesting one

This is ARTEX-specific and is the mechanism that keeps a very wide graph legible. Pure algorithms are
in `agent/coldgraph.go` (no DB, no LLM), orchestration in `agent/compaction.go`, persistence in
`db/digest.go`.

- **Hot** = any node that can reach a live intent (`open`/`running`/`paused`) by walking downstream,
  i.e. all ancestors of a live intent, the live intents themselves, and their direct children —
  "any live branch keeps the whole chain hot" falls out of the ancestor walk
  (`agent/coldgraph.go:82-133`).
- **Cold-eligible** = `intent` or `fact` nodes that are not hot (`:98`, `:137-145`). Goals, findings,
  hints and digests never fold.
- **Debounce R=6 planner rounds**: a node must be continuously cold for 6 of *this exploration's* own
  rounds, measured from the round it *first* went cold (`cold_since_round`), not the round it last
  went hot (`:46`, `:162-192`; column comment `db/schema.sql:202-206`).
- **Grouping** K=2: union-find over real cold↔cold edges, then a rescue pass joining leftover
  singletons that share a common external parent (the "hot hub with flat dead leaves" case); external
  parents become *anchors* fed to the summariser as context but never members (`:194-279`).
- **Trigger**: minor when ≥20 eligible-cold nodes are not yet covered; major when ≥8 active digests
  exist; 60 s cooldown, one compaction per task at a time, 5 min cap
  (`agent/compaction.go:39-41`, `:52-64`, `:102-127`). Minor appends segments; major re-derives the
  whole grouping from source, reuses bodies whose signature is unchanged (sha256 over member ids +
  content versions + anchor ids + versions), supersedes stale digests and inserts replacements in one
  transaction (`:213-280`, `:286-295`).
- **Safety**: after the LLM call the graph is re-read and any member that went hot meanwhile is
  dropped; a block that dissolves below K is not written (`:318-360`). A failed compression aborts the
  whole major without retiring anything, precisely because a retired digest with no replacement would
  strand members below both thresholds (comment at `:262-274`).
- **Prompt** for the body: synthesize causality, preserve distinctions and evidence strength, keep
  node ids, no speculation (`compressionSystemPrompt`, `agent/compaction.go:642-662`), plus the shared
  untrusted-data tail (`agent/compaction.go:639-640`).
- **Effect on the planner**: covered members disappear from `recent_facts` / `recent_done_intents` and
  are represented by digest bodies in `cold_digests` (`agent/tools.go:605-619`, `:750-757`), with a
  render-time revival check so a covered node that has since become hot reappears in full
  (`:610-619`). `expand_digest(id)` restores members by id — the digest is explicitly lossless in the
  data model, only the *prompt* is lossy.

---

## What this does well

1. **Evidence-gated completion that fails closed.** `prove_goal` is the single door to `done`, and it
   re-verifies provenance, activity linkage, verbatim evidence lines and live traffic binds at the
   moment of proof (`agent/tools.go:1626-1792`, `db/finding_traffic.go:537-…`). `target_response`
   facts are explicitly disqualified (`:1691-1695`). This is stricter than most commercial pentest
   agents, and it is the part I would copy first.
2. **Goal invalidation is symmetric.** Because `proves` edges are kept, demoting the underlying
   finding re-opens the goal it closed (`db/notification.go:586-624`). Facts and findings are not
   write-once history in the reasoning layer.
3. **Claim fencing.** Random token + heartbeat + fenced settle + expired-claim sweep means a crashed
   worker's intent is recoverable without a duplicate run, and a zombie worker cannot overwrite its
   successor (`db/exploration.go:1379-1471`, `server/engine.go:1340-1364`).
4. **Distinct failure taxonomies per intent state.** `done` / `exhausted` / `blocked` / `stopped` are
   not cosmetic; the planner prompt branches on them to decide "continue from progress" vs "re-dispatch
   the same" vs "change tactics" (`server/engine.go:1821-1839`, `agent/planner.go:511-513`).
5. **Round isolation.** A fresh session per round + a stable system prompt is cheap, cache-friendly,
   and immune to the "context rot" that long-running agent loops suffer. Cross-round memory in the DB
   rather than the transcript is the right default for an auditable security tool.
6. **Cold digests are real graph algorithms, unit-testable without a DB or an LLM**
   (`agent/coldgraph.go:1-14`), with a liveness recheck at commit (`agent/compaction.go:318-360`) — this
   is materially better engineering than "summarize the last N messages".
7. **Loop breakers are specific and named**, not a generic repetition counter: poll-with-sleep,
   identical tool failure, constant-response sweep, idle turn, route-exhaustion claims, stagnation
   (`agent/antipoll.go`, `agent/failloop.go`, `agent/gate_constant.go`, `agent/tools.go:44-108`).
8. **Untrusted-data handling is honest about its limits.** The envelope is code-owned, nonce-framed,
   and the comment states plainly that it "cannot stop a model from following it"
   (`agent/data_envelope.go:14-24`), with the operator's own text kept outside the frame
   (`:126-151`).

## Where this design leaks

Ordered by how much they would cost an autonomous Web3 / bug-bounty hunter.

**L1. The goal ontology has no "infeasible" state, and the terminal conditions are proof-or-clock.**
Goals are `open/met/abandoned` only (`db/schema.sql:192`). In bug bounties — and even more in smart
contracts, where most hypotheses end in "no bug here" — the common outcome is *negative*. There is no
way for the agent to conclude "this goal cannot be met by this method" and have the task settle; the
goal stays open, the planner keeps being woken, and the task ends only on an operator waiver
(`db/exploration.go:386-416`) or the deadline. Budget-exhaustion *is* handled, but as an incomplete
result: the fact write-back instructions say "budget exhaustion is incomplete work, not a negative
result" (`agent/planner_progress.go:258`).

**L2. Termination can silently stop without terminating.** When the planner makes no dispatchable
progress three times on unchanged input it enters `needs_attention` (`db/planner_progress.go:93`,
`:111`) and `PlanningAllowed` returns false for every round until the input fingerprint changes or an
operator calls `ResumePlanning` (`:151-167`). Nothing changes the task's status
(`server/engine.go:1191-1198`). With `timeout_seconds=0` — the default (`db/tasks.go:46`) — the result
is a task that is `running`, has no planner, no queued work, and no notification. For an unattended
fleet this is the worst failure mode: it looks alive and is dead.

**L3. Dedup is lexical, digit-blind, and only in-flight.** `normalizeDirection` collapses digits to
`#` and lowercases (`agent/tools.go:27-42`); a duplicate needs the *exact same* normalised string plus
a shared asset/parent (`agent/duplicate_intent.go:80-115`); only `open/running/paused` count (`:15-22`);
store errors fail open (`:129-133`). Concretely, for a Web3 hunter:
- "fuzz `withdraw(uint256)` on 0xabc… for reentrancy" and "fuzz withdraw() on 0xabc… for reentrancy
  with a state-changing callback" are **different fingerprints** → both dispatched, both cost a worker
  run, and the mutation lease does not apply because they are read-only simulations.
- Re-dispatching a *finished* direction is only policed by prompt text and the 3-repeat stagnation
  heuristic, which has the same fingerprint weakness (`agent/tools.go:85-97`).
- Because assets are compared as id sets, the same test against a fork of the same contract on a
  different chain id is never a duplicate (different asset), and the same test against the same asset
  with a *different* asset list is never a duplicate either.

**L4. Several of the most expensive behavioural rules are prompt-only.**
- "at most 4 intents" (`agent/planner.go:531`) — no code cap.
- "probe at most 3 times before stopping" for the planner's own Bash (`:504-507`) — not enforced; the
  planner has the full default tool set (`:632`) and can spend its entire round curling the target.
- "at most one re-examination per negative direction" (`:496`).
- "dispatch serial chains one step at a time" (`:529`).
A model that drifts from these costs money on every round, and the only backstop is the budget, which
is off by default (§4.1). If you are building this for bounty work, these three rules in particular
must be re-implemented as code, not prose.

**L5. Feedback latency from quiet mode.** With `plan_quiet_mode` defaulting to true
(`db/tasks.go:536`), an edge wake is skipped and its triggers drained whenever the open-goal set is
unchanged and any work is in flight (`server/engine.go:1054-1064`, `:1205-1209`). A hint, or the
completion of an unrelated intent, can therefore be invisible to the planner for up to the heartbeat
floor of 600 s (`db/tasks.go:106`). In a competitive bounty, a 10-minute re-plan delay after a
promising fact is a real handicap — and the trigger text (which contained the worker's conclusion) is
discarded, so the planner later has to re-read the graph to notice.

**L6. Priority is write-once, so "steering" cannot steer.** No code path changes an intent's
`priority` after insert; ordering is `priority DESC, id ASC` (`db/exploration.go:1309-1321`). Hints
and facts cannot promote, demote, or retire queued work. The only levers on in-flight work are
`steer_work` and `kill_work`. If your frontier is meant to be re-weightable as evidence arrives, this
design gives you nothing — and note that the planner is told to re-derive priorities from scratch each
round, which only affects *new* intents.

**L7. Hints never expire.** The `hint` node has a `consumed` state in the CHECK constraint
(`db/schema.sql:195`) that no code ever writes. Up to 50 hints are re-injected into every round's
overview (`agent/tools.go:538-554`). On a 12-hour engagement that is a growing block of stale
instructions, each of which the model is told to "adjust directions accordingly". There is no
"supersede hint", no "hint applied at round N" marker.

**L8. Evidence proving is HTTP-shaped.** A finding can only close a goal if it has a bound
`traffic_ref` whose host matches the finding's asset and whose traffic exists in the live capture
store (`agent/tools.go:1754-1762`, `db/finding_traffic.go:537-…`). For on-chain findings the only
accepted substitute is a `tool_output` fact whose **every evidence line appears verbatim** in a
recorded tool result (`:1717-1730`) — i.e. a CLI transcript. There is no equivalent "verified
transaction" proof object: no chain id + tx hash + block + state-diff binding, no re-execution check
against a pinned fork block. Two consequences: (a) a genuine contract bug proven by a Foundry test may
be unprovable in this model unless the model formats its evidence as verbatim CLI output; (b) the
agent's incentive is to produce *quotable text*, not a reproducible artifact — exactly the wrong
incentive for PoC-gated bounty payouts.

**L9. The mutation lease is not a lock you can rely on for stateful targets.** It is an in-memory
`map` per engine process (`intercept/stateful_guard.go:104-117`) keyed by `taskID\0host`, acquired by
regex classification of command text (`:571-667`), with a 900 s heartbeat TTL. Holes: a Python/Node
script that sends POSTs without literal `method: "POST"`/`http.Post` may not be classified; a restart
drops every lease; two engine replicas do not see each other's leases. For a Web3 target where a
multi-transaction exploit chain must be strictly serialised against a real nonce sequence, this
provides no guarantee, and "read-only calls remain parallel" (`:112-113`) is precisely the assumption
that breaks against a shared fork or a rate-limited RPC endpoint.

**L10. Cost grows linearly with graph width, not with information.** Every round re-reads up to 1000
facts, 1000 findings, 300 intents and 5000 edges, then renders bounded caps (`agent/tools.go:592`,
`:620-667`). Cold digests shrink the *rendered* portion only. On a target with a large asset graph and
a chatty worker, the fixed per-round cost dominates and the planner is mostly re-reading things it has
already digested. There is no incremental "what changed since round N" channel other than the trigger
block.

**L11. Loop breakers are three-strike textual heuristics.** Exact-response-hash for polls
(`agent/antipoll.go:91-108`), exact tool+input+error for failures (`agent/failloop.go:50-60`), a
constant-response counter for sweeps (`agent/gate_constant.go`). A model that alternates two probes, or
adds a harmless header to change the request, resets every counter. `turbo` mode converts these into
`exhausted` (`server/engine.go:1707-1723`), which is better, but still only fires on exact identity.

**L12. One planner, one round at a time, and a long round blocks everything.** `planOnce` runs inside
the single `plannerLoop` goroutine (`server/engine.go:1082`, `:1014`). A round can take up to
`run_seconds` (default 1200 s, `db/config.go:547`) or until the task deadline (`agent/taskclock.go:99`).
During that window no new intent can be created, so if the frontier drains while a round is running,
workers idle. Similarly `Engine.SteerWork` only accepts messages for registered running work
(`server/engine.go:669-683`), so a message that arrives between claim and registration is lost with an
error, not queued.

**L13. Findings that are "proved but not registered" need a human-shaped prompt to recover.** The
system knows the defect exists (three runs in twelve had fact-producing intents that registered
nothing, `agent/planner.go:436-440`) and its fix is a prompt block asking the planner to decide
explicitly (`:441-466`). That is a symptom: facts carry no "this is a defect" flag, so the link between
evidence and payable output is a judgement the cheapest possible model call has to make every round.

**L14. Docs vs code, minor.** `README.md:29` says "a planner splits a goal into intents" — in code the
goal *decomposition* is a separate one-shot agent (`agent/goals.go:120-236`) that runs at task
creation, and the planner only generates intents. `README.md:196` says the loop runs "until
`prove_goal` closes the task" — it omits the goalless drain path (`server/engine.go:1155-1184`), the
operator-waiver path (`db/exploration.go:386-416`), and the `needs_attention` dead end
(`db/planner_progress.go:93`). `README.md:32`'s "every autonomous action passes through … budgets" is
undercut by budgets being off by default (`README.md:739`).

---

## Design implications for our Web3/bb hunter (short)

- Keep the **evidence gate** idea; replace the evidence *types*. A verifiable proof for us is
  `(chain_id, block, tx_or_call, state_diff, reproduction_command)` re-executed in a pinned fork,
  not "a finding with a bound HTTP snapshot".
- Keep **claim fencing + heartbeat**; it is correct and cheap.
- Replace **goal states** with `open/met/refuted/infeasible`, and make `refuted` a first-class
  terminal for a hypothesis with an evidence object. Bounties are mostly negative results.
- Replace **summary-fingerprint dedup** with a structured test key: `(asset/contract, function, bug
  class, actor, method)`. LLM prose is not a dedup key.
- Make **priority a function of the frontier**, recomputed when evidence lands, not a write-once int.
- Make the **budget mandatory** (tokens *and* wall clock) and make exhaustion a distinct terminal
  state with a machine-readable partial report.
- Make **no-progress a terminal state**, not a silent pause.
