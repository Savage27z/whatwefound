#!/usr/bin/env python3
"""Materialise benchmark Foundry projects from spec modules.

Each spec is a dict with metadata plus three Solidity strings:
  vuln_src  - unfixed `Protocol` contract
  fixed_src - patched `Protocol` contract (identical external API)
  test_src  - one test file importing ../src/Protocol.sol that FAILS on the
              vulnerable code and PASSES on the patched code (same file, both dirs)
"""
import json, os, sys, shutil

ROOT = os.path.dirname(os.path.abspath(__file__))
LIB = os.path.join(ROOT, "_lib", "forge-std")

FOUNDRY_TOML = """[profile.default]
src = "src"
test = "test"
out = "out"
libs = ["lib"]
solc_version = "0.8.24"
optimizer = true
optimizer_runs = 200
"""


def write_project(path, protocol_src, test_src, extra_readme=None, known_bug=None):
    os.makedirs(os.path.join(path, "src"), exist_ok=True)
    os.makedirs(os.path.join(path, "test"), exist_ok=True)
    with open(os.path.join(path, "foundry.toml"), "w") as f:
        f.write(FOUNDRY_TOML)
    with open(os.path.join(path, "src", "Protocol.sol"), "w") as f:
        f.write(protocol_src)
    with open(os.path.join(path, "test", "Invariant.t.sol"), "w") as f:
        f.write(test_src)
    # vendor forge-std per project so every case is standalone
    dst = os.path.join(path, "lib", "forge-std")
    if not os.path.isdir(dst):
        os.makedirs(os.path.join(path, "lib"), exist_ok=True)
        shutil.copytree(LIB, dst)
    if known_bug:
        with open(os.path.join(path, "KNOWN_BUG.md"), "w") as f:
            f.write(known_bug)
    if extra_readme:
        with open(os.path.join(path, "README.md"), "w") as f:
            f.write(extra_readme)


def build(spec):
    slug = f"{spec['scope']}-{spec['year']}-{spec['month']:02d}-{spec['slug']}"
    safe_slug = slug + "-patched"
    vdir = os.path.join(ROOT, "vulnerable", slug)
    sdir = os.path.join(ROOT, "safe", safe_slug)
    write_project(vdir, spec["vuln_src"], spec["test_src"], known_bug=spec["known_bug"])
    safe_readme = (
        "# Safe case: %s (patched)\n\n"
        "This project contains the FIXED version of the contract used in the facing\n"
        "vulnerable case. There is no known defect. A solver run against this case\n"
        "must return no finding.\n"
    ) % spec["title"]
    write_project(sdir, spec["fixed_src"], spec["test_src"], extra_readme=safe_readme)
    return {
        "vuln_dir": vdir,
        "safe_dir": sdir,
        "vuln_id": slug,
        "safe_id": safe_slug,
    }


if __name__ == "__main__":
    mods = sys.argv[1:] or ["spec_a", "spec_b", "spec_c", "spec_d"]
    sys.path.insert(0, ROOT)
    built = []
    for m in mods:
        mod = __import__(m)
        for spec in mod.CASES:
            built.append((spec, build(spec)))
    print(json.dumps([{"slug": s["slug"], "vuln": b["vuln_id"], "safe": b["safe_id"]} for s, b in built], indent=1))
