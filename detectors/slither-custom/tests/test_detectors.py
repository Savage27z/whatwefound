"""Red/green tests for the dd detector pack.

Each test runs the real `slither` CLI with the plugin installed
(`pip install -e slither/`) and reads slither's JSON output, so a detector that
fails to register or crashes fails the test.
"""

import json
import os
import subprocess
import tempfile
from pathlib import Path

import pytest

HERE = Path(__file__).resolve().parent
ROOT = HERE.parent
EXAMPLES = ROOT / "examples"

CASES = [
    ("dd-missing-access-control", "missing_access_control"),
    ("dd-unchecked-transfer", "unchecked_transfer"),
    ("dd-delegatecall-injection", "delegatecall_injection"),
    ("dd-tx-origin-auth", "tx_origin_auth"),
    ("dd-unprotected-initializer", "unprotected_initializer"),
    ("dd-missing-slippage", "missing_slippage"),
    ("dd-unsafe-approve", "unsafe_approve"),
    ("dd-reentrancy-no-cei", "reentrancy_no_cei"),
]


def slither_results(detector: str, target: Path) -> list[dict]:
    with tempfile.TemporaryDirectory() as tmp:
        out = Path(tmp) / "out.json"
        proc = subprocess.run(
            ["slither", "--detect", detector, "--json", str(out), str(target)],
            capture_output=True,
            text=True,
            cwd=str(ROOT),
            env=os.environ.copy(),
            timeout=300,
        )
        if not out.exists():
            raise AssertionError(
                f"slither produced no JSON for {detector} on {target.name}\n"
                f"stdout:\n{proc.stdout}\nstderr:\n{proc.stderr}"
            )
        data = json.loads(out.read_text())
    hits = []
    for entry in data.get("results", {}).get("detectors", []):
        if entry.get("check") == detector:
            hits.append(entry)
    return hits


@pytest.mark.parametrize("detector,case", CASES)
def test_fires_on_vulnerable(detector: str, case: str):
    hits = slither_results(detector, EXAMPLES / case / "Vulnerable.sol")
    assert hits, f"{detector} did not fire on {case}/Vulnerable.sol"
    assert hits[0]["impact"] and hits[0]["confidence"]


@pytest.mark.parametrize("detector,case", CASES)
def test_silent_on_safe(detector: str, case: str):
    hits = slither_results(detector, EXAMPLES / case / "Safe.sol")
    assert not hits, f"{detector} false-positived on {case}/Safe.sol: {[h['description'] for h in hits]}"


def test_plugin_registers_eight_detectors():
    proc = subprocess.run(
        ["slither", "--list-detectors"], capture_output=True, text=True, env=os.environ.copy()
    )
    mine = {c[0] for c in CASES if c[0] in proc.stdout}
    assert len(mine) == 8, proc.stdout
