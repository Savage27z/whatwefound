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
  why TEXT, payload TEXT, created REAL);

CREATE TABLE IF NOT EXISTS intent (
  id TEXT PRIMARY KEY, goal TEXT, kind TEXT, probe TEXT, state TEXT DEFAULT 'open',
  created REAL, detail TEXT);

CREATE TABLE IF NOT EXISTS fact (
  id TEXT PRIMARY KEY, goal TEXT, intent TEXT, summary TEXT, detail TEXT,
  confidence TEXT, created REAL);

CREATE TABLE IF NOT EXISTS finding (
  id TEXT PRIMARY KEY, goal TEXT, title TEXT, cls TEXT, poe INTEGER DEFAULT 0,
  status TEXT DEFAULT 'claimed', evidence TEXT, created REAL);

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

    def add_intent(self, goal, kind, probe, detail=""):
        iid = f"i:{goal}:{abs(hash((kind, probe))) % 10**10}"
        self.db.execute("INSERT OR IGNORE INTO intent(id,goal,kind,probe,state,created,detail) "
                        "VALUES(?,?,?,?, 'open', ?, ?)", (iid, goal, kind, probe, time.time(), detail))
        self.db.execute("INSERT OR IGNORE INTO edge(src,dst,kind) VALUES(?,?, 'spawns')", (goal, iid))
        return iid

    def add_fact(self, goal, intent, summary, detail="", confidence="observed"):
        fid = f"f:{goal}:{abs(hash(summary)) % 10**10}"
        self.db.execute("INSERT OR REPLACE INTO fact(id,goal,intent,summary,detail,confidence,created) "
                        "VALUES(?,?,?,?,?,?,?)", (fid, goal, intent, summary, detail, confidence, time.time()))
        if intent:
            self.db.execute("INSERT OR IGNORE INTO edge(src,dst,kind) VALUES(?,?, 'yields')", (intent, fid))
        self.db.execute("INSERT OR IGNORE INTO edge(src,dst,kind) VALUES(?,?, 'derived_from')", (fid, goal))
        return fid

    def add_finding(self, goal, title, cls, poe, status, evidence):
        fid = f"x:{goal}:{abs(hash(title)) % 10**10}"
        self.db.execute("INSERT OR REPLACE INTO finding(id,goal,title,cls,poe,status,evidence,created) "
                        "VALUES(?,?,?,?,?,?,?,?)", (fid, goal, title, cls, poe, status,
                                                    json.dumps(evidence), time.time()))
        self.db.execute("INSERT OR IGNORE INTO edge(src,dst,kind) VALUES(?,?, 'proves')", (fid, goal))
        return fid

    # --- state -----------------------------------------------------------------
    def close_goal(self, gid, state):
        assert state in ("met", "exhausted", "blocked"), state
        self.db.execute("UPDATE goal SET state=? WHERE id=?", (state, gid))

    def close_intent(self, iid, state="done"):
        self.db.execute("UPDATE intent SET state=? WHERE id=?", (state, iid))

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

    def summary(self, task):
        g = self.goals(task, None)
        found = self.findings(task)
        return {
            "task": task,
            "goals": len(g),
            "goals_open": sum(1 for x in g if x["state"] == "open"),
            "goals_met": sum(1 for x in g if x["state"] == "met"),
            "goals_exhausted": sum(1 for x in g if x["state"] == "exhausted"),
            "intents": self.db.execute(
                "SELECT COUNT(*) c FROM intent i JOIN goal g ON g.id=i.goal WHERE g.task=?", (task,)
            ).fetchone()["c"],
            "findings": len(found),
            "findings_with_poe4": sum(1 for f in found if f["poe"] >= 4),
            "facts": self.db.execute(
                "SELECT COUNT(*) c FROM fact f JOIN goal g ON g.id=f.goal WHERE g.task=?", (task,)
            ).fetchone()["c"],
        }
