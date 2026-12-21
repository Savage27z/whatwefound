#!/usr/bin/env python3
"""Check a findings document against the evidence contract before it is sent.

A finding is a claim with a shape. Ours has five parts, and every one of them has
already caught a false positive on a live target:

  1. the request that shows the behaviour, and the response it produced
  2. a **control** — the same request in the shape that should behave safely, so
     "different" is measured rather than assumed
  3. **counterevidence** — the strongest case against the finding being real or
     being that severe. "None" is not an answer
  4. a **confidence** with a rationale, not a feeling
  5. the conditions under which severity would move, up or down

Anything that fails this is a note. Sending notes is how a bounty programme learns
to ignore you.

    python3 tools/report_check.py findings.md
    python3 tools/report_check.py findings.md --json out.json

Exit 1 when a finding is incomplete.
"""

from __future__ import annotations

import argparse
import json
import re
import sys

SEVERITIES = ("critical", "high", "medium", "low", "informational")
NOT_A_FINDING = ("tested and not vulnerable", "notes", "scope", "summary", "appendix", "timeline")

REQUIRED = {
    "evidence": re.compile(r"```|->\s|→\s|^\s*(?:GET|POST|PUT|DELETE)\s+/", re.MULTILINE),
    "control": re.compile(r"\bcontrol\b", re.IGNORECASE),
    "counterevidence": re.compile(r"counter-?evidence", re.IGNORECASE),
    "confidence": re.compile(r"\bconfidence\b", re.IGNORECASE),
    "severity move": re.compile(
        r"severity[^.\n]{0,40}\b(?:raise|rise|lower|drop|fall|move|change|increase|decrease|up|down)\b",
        re.IGNORECASE,
    ),
}

EMPTY = re.compile(r"^(?:|-|n/?a|none|nil|nothing|tbd|todo)\.?$", re.IGNORECASE)


def findings_of(text: str) -> list[tuple[str, str]]:
    """Split a report into (heading, body) blocks for the parts that are findings."""
    blocks: list[tuple[str, str]] = []
    current: str | None = None
    body: list[str] = []
    for line in text.splitlines():
        if line.startswith("## "):
            if current is not None:
                blocks.append((current, "\n".join(body)))
            current, body = line[3:].strip(), []
        elif current is not None:
            body.append(line)
    if current is not None:
        blocks.append((current, "\n".join(body)))
    out = []
    for heading, body in blocks:
        lowered = heading.lower()
        if any(marker in lowered for marker in NOT_A_FINDING):
            continue
        out.append((heading, body))
    return out


def severity_of(heading: str, body: str) -> str | None:
    for name in SEVERITIES:
        if re.search(rf"\b{name}\b", heading, re.IGNORECASE) or re.search(rf"severity:?\s*\**{name}\**", body, re.IGNORECASE):
            return name
    return None


def check_block(heading: str, body: str) -> dict:
    missing = [name for name, pattern in REQUIRED.items() if not pattern.search(body)]
    severity = severity_of(heading, body)
    if severity is None:
        missing.append("severity")
    for name in ("counterevidence", "confidence"):
        pattern = REQUIRED[name]
        if pattern.search(body):
            # a heading or label with nothing after it does not count
            for match in pattern.finditer(body):
                tail = body[match.end():match.end() + 200].strip(" :*—-\n")
                first = tail.splitlines()[0].strip() if tail else ""
                if EMPTY.match(first) or not first:
                    if name not in missing:
                        missing.append(name + " (empty)")
    return {"heading": heading, "severity": severity, "missing": missing}


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("path")
    parser.add_argument("--json", metavar="PATH")
    args = parser.parse_args()

    try:
        text = open(args.path, encoding="utf-8", errors="replace").read()
    except OSError as exc:
        print(f"cannot read {args.path}: {exc}", file=sys.stderr)
        return 2

    blocks = findings_of(text)
    if not blocks:
        print(f"no findings found in {args.path} (headings starting with '## ')")
        return 2

    results = [check_block(heading, body) for heading, body in blocks]
    incomplete = [r for r in results if r["missing"]]

    for row in results:
        state = "ok" if not row["missing"] else "INCOMPLETE"
        print(f"[{state:10}] {row['heading']}" + (f"  ({row['severity']})" if row["severity"] else ""))
        if row["missing"]:
            print(f"             missing: {', '.join(row['missing'])}")

    print(f"\n{len(results) - len(incomplete)}/{len(results)} finding(s) ready to send")
    if args.json:
        with open(args.json, "w", encoding="utf-8") as handle:
            json.dump({"path": args.path, "results": results}, handle, indent=2)
        print(f"wrote {args.json}")
    return 1 if incomplete else 0


if __name__ == "__main__":
    raise SystemExit(main())
