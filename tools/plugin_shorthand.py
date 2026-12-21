#!/usr/bin/env python3
"""Find shorthand plugin identifiers whose bare registry name is unclaimed.

Plugin ecosystems let configuration name a plugin by shorthand — eslint's
`sort-keys-fix` means `eslint-plugin-sort-keys-fix`. A resolver that builds a
dependency spec from that shorthand instead of applying the prefix rule fetches
the *bare* name. If the bare name is unclaimed on the registry, whoever claims
it gets install-and-execute inside the build (record:
npm-2026-12-plugin-shorthand-resolution-rce).

This tool answers one question per candidate: does the bare name resolve on
the registry? A 404 is a candidate, not a finding — the resolver has to be
shown resolving shorthand to a bare name before anything is payable.

    python3 tools/plugin_shorthand.py --repo ~/src/target
    python3 tools/plugin_shorthand.py --repo . --json out.json
    python3 tools/plugin_shorthand.py --selftest

Exit 1 when at least one unclaimed bare name was found.
"""

from __future__ import annotations

import argparse
import json
import os
import re
import sys
import urllib.error
import urllib.request

PREFIXES = {
    "eslint": "eslint-plugin-",
    "stylelint": "stylelint-",
    "prettier": "prettier-plugin-",
    "babel": "babel-plugin-",
    "postcss": "postcss-",
    "remark": "remark-",
    "rollup": "rollup-plugin-",
    "vite": "vite-plugin-",
}

CONFIG_GLOBS = (
    ".eslintrc", ".eslintrc.json", ".eslintrc.yml", ".eslintrc.yaml",
    ".eslintrc.js", ".eslintrc.cjs", "eslint.config.js", "eslint.config.mjs",
    "eslint.config.cjs", ".stylelintrc", ".stylelintrc.json",
    ".babelrc", ".babelrc.json", "babel.config.json", "babel.config.js",
    ".prettierrc", ".prettierrc.json", "postcss.config.js", ".remarkrc",
    "package.json",
)

PLUGIN_KEYS = ("plugins",)

SKIP_DIRS = {".git", "node_modules", "dist", "build", "vendor", ".venv", "venv", "__pycache__"}


def canonical(name: str, ecosystem: str) -> str:
    """The name a shorthand is supposed to stand for."""
    prefix = PREFIXES[ecosystem]
    if name.startswith("@"):
        scope, _, rest = name.partition("/")
        if not rest:
            return f"{scope}/{prefix.rstrip('-')}"
        return name if rest.startswith(prefix) else f"{scope}/{prefix}{rest}"
    if name.startswith(prefix):
        return name
    if name.startswith("eslint:") or name.startswith("plugin:"):
        return name
    return f"{prefix}{name}"


def is_shorthand(name: str, ecosystem: str) -> bool:
    return canonical(name, ecosystem) != name


def manifest_plugins(doc, ecosystem: str) -> list[str]:
    """Pull plugin identifiers out of a parsed config object."""
    found: list[str] = []

    def walk(node):
        if isinstance(node, dict):
            for key, value in node.items():
                if key in PLUGIN_KEYS:
                    found.extend(flatten(value))
                elif key == "eslintConfig":
                    walk(value)
        elif isinstance(node, list):
            for item in node:
                walk(item)

    def flatten(value):
        if isinstance(value, str):
            return [value]
        if isinstance(value, list):
            return [v for v in value if isinstance(v, str)]
        if isinstance(value, dict):
            return [k for k in value]
        return []

    walk(doc)
    # `eslint:recommended` and friends are core presets, not packages.
    out = []
    for name in found:
        if not name or name.startswith(("eslint:", "plugin:", ".")) or "/" == name.strip():
            continue
        out.append(name.strip())
    return out


def string_array_after(text: str, key: str) -> list[str]:
    """For JS config files: pull the string literals out of `key: [...]`."""
    results: list[str] = []
    for match in re.finditer(rf"\b{key}\s*:\s*\[([^\]]*)\]", text, re.S):
        body = match.group(1)
        results.extend(re.findall(r"['\"]([^'\"]+)['\"]", body))
        results.extend(re.findall(r"`([^`]+)`", body))
    return results


def package_of(spec: str) -> str:
    """`pkg/sub` and `@scope/pkg/sub` resolve to their package."""
    if spec.startswith("@"):
        parts = spec.split("/")
        return "/".join(parts[:2]) if len(parts) > 1 else spec
    return spec.split("/")[0]


REQUIRE_RE = re.compile(r"""(?:require\(|from\s+)\s*['"]([^'"]+)['"]""")


def bare_requires(text: str) -> list[str]:
    """Package specifiers pulled in directly by a config file. A config that
    requires a bare name which is not a plugin prefix and is not published is
    the resolver bug itself, seen from the consumer side."""
    out = []
    for spec in REQUIRE_RE.findall(text):
        if spec.startswith((".", "/")) or spec.startswith("node:"):
            continue
        if not out or spec not in out:
            out.append(spec)
    return out


def scan_file(path: str) -> list[tuple[str, str]]:
    """Return (ecosystem, plugin identifier) pairs found in one config file."""
    try:
        text = open(path, encoding="utf-8", errors="replace").read()
    except OSError:
        return []

    lowered = os.path.basename(path).lower()
    ecosystem = "eslint"
    for key in PREFIXES:
        if key in lowered:
            ecosystem = key
            break

    pairs: list[tuple[str, str]] = []
    if lowered.endswith(".json") or lowered == ".eslintrc" or lowered == ".swcrc":
        try:
            doc = json.loads(text)
        except json.JSONDecodeError:
            doc = None
        if doc is not None:
            for name in manifest_plugins(doc, ecosystem):
                pairs.append((ecosystem, name))
            for key in PREFIXES:
                for name in manifest_plugins(doc.get(key, {}), key) if isinstance(doc, dict) else []:
                    pairs.append((key, name))
            return pairs

    for name in string_array_after(text, "plugins"):
            pairs.append((ecosystem, name))
    return pairs


def walk_configs(root: str) -> list[str]:
    hits: list[str] = []
    for dirpath, dirnames, filenames in os.walk(root):
        dirnames[:] = [d for d in dirnames if d not in SKIP_DIRS]
        for filename in filenames:
            if filename in CONFIG_GLOBS:
                hits.append(os.path.join(dirpath, filename))
    return hits


def registry_state(name: str, timeout: float, cache: dict) -> str:
    """claimed | unclaimed | scoped-unclaimed | unknown"""
    if name in cache:
        return cache[name]
    url = "https://registry.npmjs.org/" + name.replace("/", "%2F")
    req = urllib.request.Request(url, headers={"accept": "application/vnd.npm.install-v1+json"})
    try:
        with urllib.request.urlopen(req, timeout=timeout) as resp:
            state = "claimed" if resp.status == 200 else f"http-{resp.status}"
    except urllib.error.HTTPError as exc:
        state = "unclaimed" if exc.code == 404 else f"http-{exc.code}"
    except (urllib.error.URLError, TimeoutError, OSError):
        state = "unknown"
    cache[name] = state
    return state


def scope_state(name: str, timeout: float, cache: dict) -> str:
    """A scoped bare name is a namespace, not a package: it is only claimable
    by an outsider when no package in that scope exists yet. The registry has no
    public scope-lookup endpoint, so search for the scope and see whether any
    result actually sits inside it (heuristic, and reported as such)."""
    key = "@scope:" + name.lstrip("@").partition("/")[0]
    if key in cache:
        return cache[key]
    scope = key.split(":", 1)[1]
    url = "https://registry.npmjs.org/-/v1/search?text=scope:" + scope + "&size=10"
    state = "unknown"
    try:
        with urllib.request.urlopen(urllib.request.Request(url, headers={"accept": "application/json"}), timeout=timeout) as resp:
            objects = json.load(resp).get("objects", [])
        state = "taken" if any(str(o.get("package", {}).get("name", "")).startswith("@" + scope + "/") for o in objects) else "free"
    except Exception:
        state = "unknown"
    cache[key] = state
    return state


def selftest() -> int:
    cases = [
        ("sort-keys-fix", "eslint", "eslint-plugin-sort-keys-fix"),
        ("eslint-plugin-react", "eslint", "eslint-plugin-react"),
        ("@typescript-eslint", "eslint", "@typescript-eslint/eslint-plugin"),
        ("@scope/eslint-plugin-x", "eslint", "@scope/eslint-plugin-x"),
        ("tailwindcss", "prettier", "prettier-plugin-tailwindcss"),
    ]
    failures = 0
    for name, ecosystem, expected in cases:
        got = canonical(name, ecosystem)
        if got != expected:
            print(f"FAIL {name}/{ecosystem}: {got} != {expected}")
            failures += 1
    doc = {
        "eslintConfig": {"plugins": ["sort-keys-fix", "eslint-plugin-react"], "extends": ["eslint:recommended"]},
        "prettier": {"plugins": ["tailwindcss"]},
    }
    eslint = manifest_plugins(doc["eslintConfig"], "eslint")
    if "eslint:recommended" in eslint:
        print("FAIL core preset leaked into plugin list")
        failures += 1
    if manifest_plugins(doc["prettier"], "prettier") != ["tailwindcss"]:
        print("FAIL prettier plugin extraction")
        failures += 1
    print("selftest:", "PASS" if not failures else f"{failures} failure(s)")
    return 0 if not failures else 1


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("--repo", default=".", help="directory to scan (default: .)")
    parser.add_argument("--json", metavar="PATH", help="write the full candidate list here")
    parser.add_argument("--timeout", type=float, default=8.0, help="per-request timeout in seconds")
    parser.add_argument("--requires", action="store_true",
                        help="also report package specifiers the configs require directly")
    parser.add_argument("--no-net", action="store_true", help="list shorthand identifiers without querying the registry")
    parser.add_argument("--selftest", action="store_true", help="check the prefix rules offline")
    args = parser.parse_args()

    if args.selftest:
        return selftest()

    root = os.path.abspath(os.path.expanduser(args.repo))
    if not os.path.isdir(root):
        print(f"not a directory: {root}", file=sys.stderr)
        return 2

    seen: dict[tuple[str, str], list[str]] = {}
    for path in walk_configs(root):
        for ecosystem, name in scan_file(path):
            if is_shorthand(name, ecosystem):
                seen.setdefault((ecosystem, name), []).append(os.path.relpath(path, root))
        if args.requires:
            try:
                text = open(path, encoding="utf-8", errors="replace").read()
            except OSError:
                continue
            for spec in bare_requires(text):
                seen.setdefault(("require", package_of(spec)), []).append(os.path.relpath(path, root))

    if not seen:
        print(f"no shorthand plugin identifiers under {root}")
        return 0

    cache: dict[str, str] = {}
    rows = []
    for (ecosystem, name), sources in sorted(seen.items()):
        if ecosystem == "require":
            state = "unclaimed" if args.no_net else registry_state(name, args.timeout, cache)
            rows.append({
                "ecosystem": ecosystem,
                "shorthand": name,
                "canonical": name,
                "bare_registry": state,
                "canonical_registry": state,
                "scope": "n/a",
                "configs": sorted(set(sources)),
                "claimable": state == "unclaimed" and not name.startswith("@"),
            })
            continue
        expected = canonical(name, ecosystem)
        bare = "unclaimed" if args.no_net else registry_state(name, args.timeout, cache)
        prefixed = "unclaimed" if args.no_net else registry_state(expected, args.timeout, cache)
        scope = scope_state(name, args.timeout, cache) if name.startswith("@") else "n/a"
        rows.append({
            "ecosystem": ecosystem,
            "shorthand": name,
            "canonical": expected,
            "bare_registry": bare,
            "canonical_registry": prefixed,
            "scope": scope,
            "configs": sorted(set(sources)),
            "claimable": bare == "unclaimed" and scope != "taken",
        })

    candidates = [row for row in rows if row["claimable"]]
    print(f"scanned {len(seen)} identifier(s) from {len({p for row in rows for p in row['configs']})} config file(s)")
    for row in rows:
        flag = "CANDIDATE" if row["claimable"] else "ok"
        note = ""
        if row["claimable"] and row["canonical_registry"] == "claimed":
            note = "  <- shorthand is real, bare name is free"
        elif row["bare_registry"] == "unclaimed" and not row["claimable"]:
            note = f"  <- bare name is a namespace, scope {row['scope']}"
        print(f"  [{flag}] {row['ecosystem']}: {row['shorthand']} -> {row['canonical']}"
              f"  bare={row['bare_registry']} canonical={row['canonical_registry']}{note}")
        print(f"      {', '.join(row['configs'])}")

    if candidates:
        print(f"\n{len(candidates)} unclaimed bare name(s). A candidate is not a finding: show the resolver",
              "fetching the bare name (lockfile diff or install log) before reporting it.")
    else:
        print("\nno unclaimed bare names")

    if args.json:
        with open(args.json, "w", encoding="utf-8") as handle:
            json.dump({"repo": root, "rows": rows}, handle, indent=2)
        print(f"wrote {args.json}")
    return 1 if candidates else 0


if __name__ == "__main__":
    raise SystemExit(main())
