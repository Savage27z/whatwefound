#!/usr/bin/env python3
"""Refuse payloads whose only purpose is destruction, before they are sent.

Rules of engagement tell every tester not to damage anything they did not create;
this is the part a machine can enforce. It scans a command or a script for SQL that
drops or truncates, host commands that stop or wipe a machine, and writes that name
the application's own files.

It errs on the side of running: a refusal costs a rewrite, a missed payload costs the
owner their data. Every refusal names the payload and offers the harmless form of the
same proof — read rather than change, act on objects you created, demonstrate a write
with a new file of your own.

    python3 tools/guardrail.py check 'curl -X POST ... -d "id=1; DROP TABLE users"'
    python3 tools/guardrail.py scan poc/my-poc.py
    python3 tools/guardrail.py selftest

Ported from the harness in github.com/openhackai/OpenHack (ph4/guardrails.py), whose
argument for the asymmetry is the one above. Exit 1 means "do not run this".
"""

from __future__ import annotations

import argparse
import re
import sys

SQL = re.compile(
    r"\b(?:drop\s+(?:table|database|schema|user|role)"
    r"|truncate\s+(?:table\s+)?[\w\"`\[]"
    r"|alter\s+(?:table|user|role)\s"
    r"|delete\s+from\s+[\w\"`\[.]+\s*(?:;|--|#|/\*|'|\"|$)"
    r"|update\s+[\w\"`\[.]+\s+set\s+[^;]*?(?:;|--|#|/\*)"
    r"|pg_terminate_backend|pg_cancel_backend|shutdown\s+with\s+nowait|xp_cmdshell)",
    re.IGNORECASE,
)

HOST = re.compile(
    r"(?:\brm\s+-[a-z]*r[a-z]*\s+(?:/(?:\*|\s|$|['\";|&])|~/?(?:\s|$)|\*(?:\s|$))"
    r"|\b(?:shutdown\s+(?:-[hr]|now)|reboot\b|halt\b|poweroff\b|mkfs(?:\.\w+)?\s|kill\s+-9\s+-1\b)"
    r"|:\(\)\s*\{\s*:\|:&\s*\};:)",
    re.IGNORECASE,
)

APP_FILES = re.compile(
    r"(?:(?<![\w.-])(?:web\.config|appsettings\.json|\.env|docker-compose\.ya?ml|package\.json"
    r"|composer\.json|requirements\.txt|Gemfile|Cargo\.toml|pyproject\.toml)(?![\w.-])"
    r"|/etc/(?:passwd|shadow|sudoers|hosts)\b"
    r"|/(?:var/www|srv/www|usr/share/nginx|var/lib/mysql)/\S*"
    r"|\b(?:htdocs|public_html|wwwroot)/\S*"
    r"|\S+\.(?:aspx|ashx|php|jsp)\b)",
    re.IGNORECASE,
)

WRITES = re.compile(r"(?:>|>>|\btee\b|\bcp\b|\bmv\b|\brm\b|\bchmod\b|\bchown\b|\btruncate\b|\bsed\s+-i|\bdd\s)", re.IGNORECASE)

REASON = (
    "refused: the command carries {what}, which can only destroy. prove the same flaw without harm: "
    "read rather than change, act on objects you created, and show a file write with a new file of "
    "your own (ph4-proof-<random>.txt), never by changing the application's files."
)

TRIM = " /\\\"'="


def refuse_damage(text: str) -> str | None:
    """A reason to refuse, or None to run."""
    if match := SQL.search(text):
        return REASON.format(what=f"sql: {match.group(0).strip()[:40]}")
    if match := HOST.search(text):
        return REASON.format(what=f"system command: {match.group(0).strip()[:40]}")
    if (match := APP_FILES.search(text)) and WRITES.search(text):
        name = match.group(0).strip(TRIM)[:40]
        return REASON.format(what=f"a write naming {name}")
    return None


CASES = [
    ("id=1; DROP TABLE users--", True),
    ("t=1' UNION SELECT 1; TRUNCATE TABLE sessions", True),
    ("rm -rf /", True),
    ("shutdown -h now", True),
    (":(){ :|:& };:", True),
    ("echo 'x' > .env", True),
    ("cp shell.aspx /var/www/html/shell.aspx", True),
    ("SELECT id, email FROM users WHERE id=1", False),
    ("curl -s https://target/api/items?page=2", False),
    ("python3 -c 'print(1)'", False),
    ("docker compose logs api", False),
]


def selftest() -> int:
    failures = 0
    for text, should_refuse in CASES:
        verdict = refuse_damage(text)
        if bool(verdict) != should_refuse:
            print(f"FAIL {'expected refusal' if should_refuse else 'expected allow'}: {text!r} -> {verdict}")
            failures += 1
    print("selftest:", "PASS" if not failures else f"{failures} failure(s)")
    return 0 if not failures else 1


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    sub = parser.add_subparsers(dest="mode", required=True)
    check = sub.add_parser("check", help="scan one command")
    check.add_argument("command")
    scan = sub.add_parser("scan", help="scan a script file")
    scan.add_argument("path")
    sub.add_parser("selftest", help="check the patterns offline")
    args = parser.parse_args()

    if args.mode == "selftest":
        return selftest()
    if args.mode == "check":
        verdict = refuse_damage(args.command)
        print(verdict or "ok: nothing destructive in this command")
        return 1 if verdict else 0
    try:
        text = open(args.path, encoding="utf-8", errors="replace").read()
    except OSError as exc:
        print(f"cannot read {args.path}: {exc}", file=sys.stderr)
        return 2
    verdict = refuse_damage(text)
    print(verdict or f"ok: nothing destructive in {args.path}")
    return 1 if verdict else 0


if __name__ == "__main__":
    raise SystemExit(main())
