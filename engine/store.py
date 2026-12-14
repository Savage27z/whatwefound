#!/usr/bin/env python3
"""A goal graph that survives a restart.

Same four node kinds an exploration engine needs - goal, intent, fact, finding - plus the edge
kinds that make the graph worth having (spawns, derived_from, yields, proves). SQLite because a
hunt should be resumable by someone who is not you, and inspectable with `sqlite3`.

The difference from a chat transcript is that state is explicit: a goal is open until something
closes it, and "closed" has to name its evidence.
"""
import json
import os
import sqlite3
import time

SCHEMA = """
CREATE TABLE IF NOT EXISTS goal (
  id TEXT PRIMARY KEY, task TEXT, cls TEXT, priority REAL, state TEXT DEFAULT 'open',
  why TEXT, payload TEXT, created REAL, closed_reason TEXT, closed_evidence TEXT);

CREATE TABLE IF NOT EXISTS intent (
  id TEXT PRIMARY KEY, goal TEXT, kind TEXT, probe TEXT, state TEXT DEFAULT 'open',
  created REAL, detail TEXT, key TEXT, attempts INTEGER DEFAULT 0);

CREATE UNIQUE INDEX IF NOT EXISTS intent_key ON intent(key) WHERE key IS NOT NULL;

CREATE TABLE IF NOT EXISTS fact (
  id TEXT PRIMARY KEY, goal TEXT, intent TEXT, summary TEXT, detail TEXT,
  confidence TEXT, created REAL);

CREATE TABLE IF NOT EXISTS finding (
  id TEXT PRIMARY KEY, goal TEXT, title TEXT, cls TEXT, poe INTEGER DEFAULT 0,
  status TEXT DEFAULT 'claimed', evidence TEXT, created REAL,
  fingerprint TEXT, tvl_at_risk REAL, binding TEXT);

CREATE TABLE IF NOT EXISTS edge (
  src TEXT, dst TEXT, kind TEXT);

CREATE TABLE IF NOT EXISTS run (
  id TEXT PRIMARY KEY, task TEXT, target TEXT, started REAL, finished REAL, note TEXT);

CREATE INDEX IF NOT EXISTS goal_task ON goal(task, state);
CREATE INDEX IF NOT EXISTS intent_goal ON intent(goal, state);
"""


class Store:
    def __init__(self, path):
        new = not os.path.exists(path)
        self.db = sqlite3.connect(path)
        self.db.row_factory = sqlite3.Row
        self.db.executescript(SCHEMA)
        self.db.commit()
        self.is_new = new

    def close(self):
        self.db.commit()
        self.db.close()

    # --- nodes -----------------------------------------------------------------
    def add_goal(self, task, cls, priority, why="", payload=None):
        gid = f"g:{task}:{cls}"
        self.db.execute(
            "INSERT OR REPLACE INTO goal(id,task,cls,priority,state,why,payload,created) "
            "VALUES(?,?,?,?,COALESCE((SELECT state FROM goal WHERE id=?),'open'),?,?,?)",
            (gid, task, cls, priority, gid, why, json.dumps(payload or {}), time.time()))
        return gid

    def add_intent(self, goal, kind, probe, detail="", key=None):
        """`key` is the structural identity of the probe: class|function|target|method.

        It exists because a lexical fingerprint is defeated by paraphrase. "fuzz withdraw() for
        reentrancy" and "fuzz withdraw() for reentrancy with a callback" are the same experiment,
        and a system that dispatches both pays for it twice.
        """
        probe_norm = " ".join(probe.lower().split())
        iid = f"i:{goal}:{abs(hash((kind, probe_norm))) % 10**10}"
        self.db.execute(
            "INSERT OR IGNORE INTO intent(id,goal,kind,probe,state,created,detail,key) "
            "VALUES(?,?,?,?, 'open', ?, ?, ?)",
            (iid, goal, kind, probe, time.time(), detail, key))
        self.db.execute("INSERT OR IGNORE INTO edge(src,dst,kind) VALUES(?,?, 'spawns')", (goal, iid))
        if key:
            n = self.db.execute("SELECT COUNT(*) c FROM intent WHERE key=?", (key,)).fetchone()["c"]
            if n > 1:
                self.db.execute("UPDATE intent SET state='duplicate' WHERE key=? AND id<>? "
                                "AND state='open'", (key, iid))
        return iid

    def add_fact(self, goal, intent, summary, detail="", confidence="observed"):
        fid = f"f:{goal}:{abs(hash(summary)) % 10**10}"
        self.db.execute("INSERT OR REPLACE INTO fact(id,goal,intent,summary,detail,confidence,created) "
                        "VALUES(?,?,?,?,?,?,?)", (fid, goal, intent, summary, detail, confidence, time.time()))
        if intent:
            self.db.execute("INSERT OR IGNORE INTO edge(src,dst,kind) VALUES(?,?, 'yields')", (intent, fid))
        self.db.execute("INSERT OR IGNORE INTO edge(src,dst,kind) VALUES(?,?, 'derived_from')", (fid, goal))
        return fid

    def add_finding(self, goal, title, cls, poe, status, evidence, fingerprint=None,
                    tvl_at_risk=None, binding=None):
        """Merge by root-cause fingerprint rather than by title.

        The same reentrancy reported three times destroys triage trust, and title matching does not
        catch it: three differently-worded titles are one defect. The fingerprint is
        class|contract|function|invariant.
        """
        if fingerprint:
            prior = self.db.execute("SELECT id FROM finding WHERE fingerprint=? AND poe>=?",
                                    (fingerprint, poe)).fetchone()
            if prior:
                return prior["id"]
        fid = f"x:{goal}:{abs(hash((fingerprint or title))) % 10**10}"
        self.db.execute(
            "INSERT OR REPLACE INTO finding(id,goal,title,cls,poe,status,evidence,created,"
            "fingerprint,tvl_at_risk,binding) VALUES(?,?,?,?,?,?,?,?,?,?,?)",
            (fid, goal, title, cls, poe, status, json.dumps(evidence), time.time(),
             fingerprint, tvl_at_risk, json.dumps(binding or {})))
        self.db.execute("INSERT OR IGNORE INTO edge(src,dst,kind) VALUES(?,?, 'proves')", (fid, goal))
        return fid

    # --- state -----------------------------------------------------------------
    def close_goal(self, gid, state, reason=None, evidence=None):
        """`refuted` is a first-class outcome.

        Most hypotheses in a bounty are negative, and a system that cannot record "tested, not
        present, here is what I ran" leaves every negative goal open forever - which is how a task
        ends up running with no work left and looking healthy.
        """
        assert state in ("met", "refuted", "exhausted", "blocked"), state
        self.db.execute("UPDATE goal SET state=?, closed_reason=?, closed_evidence=? WHERE id=?",
                        (state, reason, json.dumps(evidence or {}) if evidence else None, gid))

    MAX_ATTEMPTS = 3

    def close_intent(self, iid, state="done"):
        self.db.execute("UPDATE intent SET state=? WHERE id=?", (state, iid))

    def attempt(self, iid):
        """Count an attempt and retire the intent once it has been retried past the cap.

        ARTEX states 'probe at most 3 times' in the prompt. A prompt is not an enforcement
        mechanism, so this is a row update.
        """
        self.db.execute("UPDATE intent SET attempts=attempts+1 WHERE id=?", (iid,))
        row = self.db.execute("SELECT attempts FROM intent WHERE id=?", (iid,)).fetchone()
        if row and row["attempts"] >= self.MAX_ATTEMPTS:
            self.db.execute("UPDATE intent SET state='exhausted' WHERE id=?", (iid,))
            return False
        return True

    def goals(self, task, state="open"):
        q = "SELECT * FROM goal WHERE task=?" + (" AND state=?" if state else "")
        args = (task, state) if state else (task,)
        return [dict(r) for r in self.db.execute(q + " ORDER BY priority DESC", args)]

    def open_intents(self, task):
        return [dict(r) for r in self.db.execute(
            "SELECT i.*, g.cls AS cls, g.priority AS priority FROM intent i JOIN goal g ON g.id=i.goal "
            "WHERE g.task=? AND i.state='open' ORDER BY g.priority DESC", (task,))]

    def findings(self, task, status=None):
        q = ("SELECT f.* FROM finding f JOIN goal g ON g.id=f.goal WHERE g.task=?"
             + (" AND f.status=?" if status else "") + " ORDER BY f.poe DESC")
        args = (task, status) if status else (task,)
        return [dict(r) for r in self.db.execute(q, args)]

    def uncovered_goals(self, task):
        """Goals with no finding and no closing reason - the ones that were never actually settled."""
        return [g for g in self.goals(task, None) if g["state"] == "open"]

    def absence(self, task):
        """Separate the four ways a goal can be missing an answer.

        Collapsing them into "unconfirmed" is how a gap disappears from a report: a goal nobody
        looked at and a goal tested and refuted are opposite facts, and a stalled goal is worse
        than either because it looks like work in progress.
        """
        out = {"not_assessed": [], "refuted": [], "stalled": [], "exhausted": [], "met": []}
        intents = {i["goal"]: i for i in self.open_intents(task)}
        for g in self.goals(task, None):
            cls = g["cls"]
            if g["state"] == "met":
                out["met"].append(cls)
            elif g["state"] == "refuted":
                out["refuted"].append(cls)
            elif g["state"] == "exhausted":
                out["exhausted"].append(cls)
            elif g["state"] == "open":
                n = self.db.execute("SELECT COUNT(*) c FROM intent WHERE goal=? AND state!='open'",
                                    (g["id"],)).fetchone()["c"]
                total = self.db.execute("SELECT COUNT(*) c FROM intent WHERE goal=?",
                                        (g["id"],)).fetchone()["c"]
                if total == 0 or n == 0:
                    out["not_assessed"].append(cls)
                elif g["id"] not in intents:
                    out["stalled"].append(cls)
                else:
                    out["not_assessed"].append(cls)
        return out

    def stalled(self, task):
        """Goals that are open with no open intents - the silent-zombie condition.

        A task in this state is not progressing and not finished. Reporting it is the difference
        between a run that failed and a run that looks fine.
        """
        open_goals = {g["id"] for g in self.goals(task, "open")}
        busy = {i["goal"] for i in self.open_intents(task)}
        return [g["cls"] for g in self.goals(task, "open") if g["id"] not in busy]

    def summary(self, task):
        g = self.goals(task, None)
        found = self.findings(task)
        return {
            "task": task,
            "goals": len(g),
            "goals_open": sum(1 for x in g if x["state"] == "open"),
            "goals_met": sum(1 for x in g if x["state"] == "met"),
            "goals_exhausted": sum(1 for x in g if x["state"] == "exhausted"),
            "goals_refuted": sum(1 for x in g if x["state"] == "refuted"),
            "goals_stalled": len(self.stalled(task)),
            "intents": self.db.execute(
                "SELECT COUNT(*) c FROM intent i JOIN goal g ON g.id=i.goal WHERE g.task=?", (task,)
            ).fetchone()["c"],
            "findings": len(found),
            "findings_with_poe4": sum(1 for f in found if f["poe"] >= 4),
            "facts": self.db.execute(
                "SELECT COUNT(*) c FROM fact f JOIN goal g ON g.id=f.goal WHERE g.task=?", (task,)
            ).fetchone()["c"],
        }
