#!/usr/bin/env python3
"""Make replay metadata internally consistent.

Two defects QA pass 2 found across the corpus:

1. `replay.available: true` with an empty `path` - the record claims an executable
   artefact exists and names no file. Downgrade to available: false and say why.
2. `replay.path` holding several comma-separated files in one string - consumers
   that open the path get a file that does not exist. Keep the first in `path`,
   list all of them in `paths_all`, and leave the intent legible.

Idempotent: running it twice changes nothing.

  python3 tools/fix_replay.py [data/records.jsonl]
"""
import json
import sys


def main(path):
    rows = [json.loads(l) for l in open(path) if l.strip()]
    fixed = {"no_path": 0, "multi_path": 0}
    for r in rows:
        rp = r.get("replay") or {}
        p = (rp.get("path") or "").strip()
        if rp.get("available") and not p:
            rp["available"] = False
            note = "QA pass 2: no executable path was recorded, so this is not replayable as written"
            rp["notes"] = (rp.get("notes") + "; " + note) if rp.get("notes") else note
            fixed["no_path"] += 1
        elif "," in p:
            parts = [x.strip() for x in p.split(",") if x.strip()]
            rp["path"] = parts[0]
            rp["paths_all"] = parts
            note = f"QA pass 2: path held {len(parts)} files; the first is in `path`, all are in `paths_all`"
            rp["notes"] = (rp.get("notes") + "; " + note) if rp.get("notes") else note
            fixed["multi_path"] += 1
        r["replay"] = rp
    with open(path, "w") as f:
        for r in rows:
            f.write(json.dumps(r) + "\n")
    print(f"  replay paths fixed: {fixed['no_path']} claimed-available-with-no-path, "
          f"{fixed['multi_path']} multi-path strings; {len(rows)} records written")


if __name__ == "__main__":
    main(sys.argv[1] if len(sys.argv) > 1 else "data/records.jsonl")
