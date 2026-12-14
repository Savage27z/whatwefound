# Verifying a finding someone else produced (including an AI agent)

Most of this repo's value dies at one step: an agent produces a finding, a human reads it, finds it
plausible, and submits it. Program triage then rejects it, and the rejection teaches nothing.

The discipline that fixes this is cheap and mechanical. Run it on every finding before it leaves the
workspace, yours or an agent's. It is the same list whether you found the bug or someone else did.

## The five checks

### 1. Read the claimed sink and every writer of the state it depends on

A finding usually says "this field is not validated". That is a hypothesis, not a finding. Open the
file and grep for the field. You need two things:

- **every write site** — not the one the agent quoted. If a second code path sanitises the value
  before the sink reads it, the bug is not there.
- **the actual comparison at the sink** — the operator, the units, the sign, and whether the branch
  is reachable in the running configuration (a `statusAlpha < minStatus` check is dead code if the
  feature is off in production).

This is the single highest-yield check. In practice a majority of agent findings die here, and they
die honestly: the writer existed, the agent did not look for it.

### 2. Re-derive the number, in both directions

If the finding claims "attacker sends N, victim loses M", recompute N from the code's own constants
and recompute M from the code's own arithmetic. Do not accept a ratio the agent computed in prose.

Then check the **units and the base**: per-entry vs per-instance, per-block vs per-epoch, bytes vs
entries, and whether the amplification is linear or bounded by a cap the agent missed. A leak that is
"14.5 MB per 22,000 entries" becomes a very different report when the attacker can only ever hold one
entry per connection.

### 3. Execute something

One of these, in order of preference:

1. A test that fails on the unfixed code and passes on the fix.
2. A PoC transaction on a fork, with the block number stated.
3. A fuzz campaign whose property holds before the change and breaks after.
4. A reproduction against a live instance, with the request and the response.

If you have none of these, the finding is a **hypothesis** and must be labelled one. That label is
not a weakness; submissions that say "I reproduced X, I could not reproduce Y" get triaged faster
than submissions that claim everything at maximum severity.

### 4. Separate what you measured from what you computed from what you assumed

Write three short lists in the report itself:

- **Measured this session**: numbers with the command or request that produced them.
- **Computed from measured inputs**: arithmetic whose inputs are in list one.
- **Assumed**: anything from documentation, a blog post, a model's memory, or a spec.

The 1.2 GB/day figure in a cluster-scoped report is the third kind unless someone ran a cluster.
Saying so costs one sentence and buys the whole report credibility.

### 5. Check the claim against the project's own documentation

Open `KNOWN_ISSUES.md`, the design doc, the config defaults, and the changelog before you submit.
Two outcomes, both useful:

- The docs **contradict the code**. That is the strongest sentence available to you, and it is what
  turns "this looks wrong" into "the project asserts A, the code does B, and here is the line".
- The docs **describe the behaviour**. Then it is a documented limitation, and the report is either
  a severity downgrade or a design complaint. Submit it as such, or not at all.

## The honest downgrade

When a finding survives checks 1-5 but the impact does not reach the severity it was written at,
**lower the severity and say why in the report**. A confirmed Medium that triage accepts is worth
more than a Critical they close as informative, and the second one burns your reputation on that
program for the next submission.

Common downgrades and their trigger:

| written as | should be | trigger |
|---|---|---|
| Critical OOM | Medium/High | the amplification needs N attacker instances, not one request |
| Critical fund loss | High/Medium | the attacker must already hold a privileged role, or the window is fixed |
| High auth bypass | Medium | the protected action is itself rate-limited or reversible |
| High novel bug | Informational | `KNOWN_ISSUES.md` documents it |

## What a rejected finding still gives you

A rejection with a reason is a corpus record. It names a class the program does not consider
in-scope-in-the-way-you-assumed, a configuration you did not check, or a mitigation you did not
model. That belongs in `patterns/` under false positives, which is why every pattern pack in this
repo carries a **false positives** section — the fastest way to be ignored is to re-send something
that was already closed as informational.
