#!/usr/bin/env python3
"""Preflight an engagement: the invariants to test, and a coverage matrix to fill.

The corpus decides *what* to attack (engine/cli.py plan). This decides what to *ask*
and records what has actually been asked, so a run can end with "everything was tried"
instead of "we ran out of ideas".

    python3 tools/preflight.py brief --protocol-type gaming
    python3 tools/preflight.py matrix --out run/matrix.json --routes routes.txt
    python3 tools/preflight.py gaps --matrix run/matrix.json --n 15
    python3 tools/preflight.py mark --matrix run/matrix.json --route "POST /api/claim" \
        --class web.business-logic --identity user --result denied --note "403 typed"

Coverage is (route x attack class x identity), the unit OpenHack's ledger uses: a route
tested by an anonymous caller has not been tested by a second user, and a route seen by
five classes has not seen the other eleven.
"""
from __future__ import annotations

import argparse
import json
import pathlib
import sys

ROOT = pathlib.Path(__file__).resolve().parents[1]
CLASSES = [
    "access_control", "authentication_and_session", "business_logic", "command_execution",
    "cross_site_scripting", "cross_site_request_forgery", "file_upload", "injection",
    "mass_assignment", "open_redirect", "path_traversal", "prototype_pollution",
    "race_condition", "server_side_request_forgery", "template_injection", "xml_external_entity",
]
IDENTITIES = ["anonymous", "user", "second_user", "privileged"]
RESULTS = ["denied", "accepted", "error", "not-tried"]


def load_invariants() -> list[dict]:
    return json.loads((ROOT / "schema" / "invariants.json").read_text())["invariants"]


def brief(protocol_type: str, limit: int) -> int:
    rows = [i for i in load_invariants() if protocol_type in i["protocol_types"]]
    if not rows:
        known = sorted({p for i in load_invariants() for p in i["protocol_types"]})
        print(f"unknown protocol type {protocol_type!r}; known: {', '.join(known)}", file=sys.stderr)
        return 2
    print(f"# preflight: {protocol_type} ({len(rows)} invariants)\n")
    for i in rows[:limit]:
        print(f"## {i['id']}\n{i['question']}\n")
        print(f"why it matters: {i['why']}")
        print(f"plan classes:   {', '.join(i['attack_classes'])}")
        print(f"grep first:     {', '.join(i['greps'])}\n")
    print("Record what each probe proved in the coverage matrix: tools/preflight.py matrix")
    return 0


def matrix(out: str, routes_file: str | None) -> int:
    routes = []
    if routes_file:
        routes = [r.strip() for r in pathlib.Path(routes_file).read_text().splitlines() if r.strip()]
    path = pathlib.Path(out)
    path.parent.mkdir(parents=True, exist_ok=True)
    data = {
        "routes": routes,
        "classes": CLASSES,
        "identities": IDENTITIES,
        "cells": {},
    }
    if path.exists():
        data = json.loads(path.read_text())
        for r in routes:
            if r not in data["routes"]:
                data["routes"].append(r)
    path.write_text(json.dumps(data, indent=1, sort_keys=True))
    total = len(data["routes"]) * len(CLASSES) * len(IDENTITIES)
    done = len(data["cells"])
    print(f"{out}: {len(data['routes'])} routes x {len(CLASSES)} classes x {len(IDENTITIES)} identities = {total} cells, {done} recorded")
    return 0


def gaps(matrix_path: str, n: int) -> int:
    data = json.loads(pathlib.Path(matrix_path).read_text())
    cells = data["cells"]
    missing = []
    for route in data["routes"]:
        for cls in data["classes"]:
            for ident in data["identities"]:
                key = f"{route}|{cls}|{ident}"
                if key not in cells:
                    missing.append((route, cls, ident))
    print(f"{len(missing)} untested of {len(data['routes']) * len(data['classes']) * len(data['identities'])}")
    for route, cls, ident in missing[:n]:
        print(f"  {route:45s} {cls:28s} as {ident}")
    return 0


def mark(matrix_path: str, route: str, cls: str, identity: str, result: str, note: str) -> int:
    if cls not in CLASSES:
        print(f"unknown class {cls!r}; one of {', '.join(CLASSES)}", file=sys.stderr)
        return 2
    if identity not in IDENTITIES or result not in RESULTS:
        print("bad identity or result", file=sys.stderr)
        return 2
    path = pathlib.Path(matrix_path)
    data = json.loads(path.read_text())
    if route not in data["routes"]:
        data["routes"].append(route)
    data["cells"][f"{route}|{cls}|{identity}"] = {"result": result, "note": note}
    path.write_text(json.dumps(data, indent=1, sort_keys=True))
    print(f"recorded {route} {cls} as {identity}: {result}")
    return 0


def main() -> int:
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    sub = ap.add_subparsers(dest="cmd", required=True)

    p = sub.add_parser("brief", help="print the invariants worth testing for a protocol type")
    p.add_argument("--protocol-type", required=True)
    p.add_argument("--limit", type=int, default=12)

    p = sub.add_parser("matrix", help="create or extend a coverage matrix")
    p.add_argument("--out", required=True)
    p.add_argument("--routes")

    p = sub.add_parser("gaps", help="show the least-tested cells")
    p.add_argument("--matrix", required=True)
    p.add_argument("--n", type=int, default=15)

    p = sub.add_parser("mark", help="record what a probe proved")
    p.add_argument("--matrix", required=True)
    p.add_argument("--route", required=True)
    p.add_argument("--class", dest="cls", required=True)
    p.add_argument("--identity", required=True)
    p.add_argument("--result", required=True, choices=RESULTS)
    p.add_argument("--note", default="")

    a = ap.parse_args()
    if a.cmd == "brief":
        return brief(a.protocol_type, a.limit)
    if a.cmd == "matrix":
        return matrix(a.out, a.routes)
    if a.cmd == "gaps":
        return gaps(a.matrix, a.n)
    return mark(a.matrix, a.route, a.cls, a.identity, a.result, a.note)


if __name__ == "__main__":
    raise SystemExit(main())
