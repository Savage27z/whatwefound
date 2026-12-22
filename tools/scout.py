#!/usr/bin/env python3
"""Map a Solana program's whole surface before anyone is assigned a lane.

The failure this tool exists for: an engagement where the surfaces were chosen from a
vendor's documentation, lanes were assigned by instruction name, and six hours went into
single-instruction authorisation tests that all passed — while the four programs that
actually held value were never opened and the one instruction that carried a
caller-supplied CPI payload was found last. Documentation is a map of what the vendor
remembers, not of what is deployed.

So: map first, assign second. This produces, for every program id given:

  identity      executable, loader tag, ProgramData address, upgrade authority, last
                deploy slot, ELF size and sha256 — the version any finding applies to
  instructions  the Anchor dispatch labels found in the binary, each with the
                discriminator sha256("global:<snake>")[0:8], sorted so an unknown label
                stands out
  seeds         the hyphenated PDA seed literals embedded in the binary
  custody       every account the program owns, with lamport totals and the largest
                holders — this is the prize list, not a guess
  lanes         a coverage plan: one lane per value-moving surface, plus the classes the
                corpus says pay on that surface

    python3 tools/scout.py --rpc https://api.mainnet-beta.solana.com \\
        <PROGRAM_ID> [<PROGRAM_ID> ...] [--dump-dir ~/.capy/work/scout] [--json map.json]

Everything here is read-only. Nothing in this tool sends a transaction.
"""

from __future__ import annotations

import argparse
import base64
import hashlib
import json
import os
import re
import subprocess
import sys
import urllib.error
import urllib.request

ALPHABET = "123456789ABCDEFGHJKLMNPQRSTUVWXYZabcdefghijkmnopqrstuvwxyz"
INDEX = {c: i for i, c in enumerate(ALPHABET)}
UPGRADEABLE = "BPFLoaderUpgradeab1e11111111111111111111111"
SYSTEM = "11111111111111111111111111111111"


def b58decode(text: str) -> bytes:
    number = 0
    for char in text:
        if char not in INDEX:
            raise ValueError(f"not base58: {char!r}")
        number = number * 58 + INDEX[char]
    body = number.to_bytes((number.bit_length() + 7) // 8, "big") if number else b""
    return b"\x00" * (len(text) - len(text.lstrip("1"))) + body


def b58encode(raw: bytes) -> str:
    number = int.from_bytes(raw, "big")
    out = ""
    while number:
        number, rem = divmod(number, 58)
        out = ALPHABET[rem] + out
    return "1" * (len(raw) - len(raw.lstrip(b"\x00"))) + out


class Rpc:
    def __init__(self, url: str, timeout: float = 45.0):
        self.url = url
        self.timeout = timeout

    def call(self, method: str, params: list):
        body = json.dumps({"jsonrpc": "2.0", "id": 1, "method": method, "params": params}).encode()
        request = urllib.request.Request(self.url, data=body, headers={"Content-Type": "application/json"})
        with urllib.request.urlopen(request, timeout=self.timeout) as response:
            payload = json.load(response)
        if "error" in payload:
            raise RuntimeError(payload["error"].get("message", "rpc error"))
        return payload["result"]

    def account(self, address: str, encoding: str = "base64", slice_: dict | None = None):
        config = {"encoding": encoding}
        if slice_:
            config["dataSlice"] = slice_
        try:
            return self.call("getAccountInfo", [address, config])["value"]
        except Exception:  # noqa: BLE001 - a missing account and a refused call look the same to the caller
            return None


LABEL_SUFFIXES = ("InstructionFallbackNotFound", "ProgramError", "Instruction", "anchor", "data",
                  "ProgramError", "Fee", "Sol", "An")


def instruction_labels(elf: bytes) -> list[str]:
    """Anchor logs `Instruction: <Name>`; those literals survive in the binary.

    Adjacent literals are concatenated in .rodata with no separator (one label can end
    where the next begins), so trim the known suffixes and keep the shortest form of any
    label that is a prefix of another — the longer spelling is two labels glued together.
    """
    raw = set()
    for match in re.findall(rb"Instruction: ([A-Z][A-Za-z0-9]{2,48})", elf):
        name = match.decode()
        for suffix in LABEL_SUFFIXES:
            if name.endswith(suffix) and len(name) > len(suffix) + 3:
                name = name[: -len(suffix)]
        raw.add(name)
    kept = []
    for name in sorted(raw):
        if any(other != name and name.startswith(other) for other in raw):
            continue
        kept.append(name)
    return kept


def seed_literals(elf: bytes) -> list[str]:
    """PDA seeds are embedded verbatim and hyphenated by convention.

    .rodata glues neighbouring literals together with no separator, so a seed is either
    bounded by non-identifier bytes (clean) or glued to another string (a prefix or suffix
    of a longer run). Take the clean ones, then split the glued ones on the boundaries
    that a hyphen implies, and keep whatever looks like a seed.
    """
    def plausible(text: str) -> bool:
        segments = text.split("-")
        return 4 <= len(text) <= 32 and len(segments) <= 4 and all(3 <= len(part) <= 12 for part in segments)

    clean = set()
    pattern = re.compile(rb"(?<![a-z0-9-])([a-z][a-z0-9]*(?:-[a-z0-9]+)+)(?![a-z0-9-])")
    for match in pattern.findall(elf):
        text = match.decode()
        if plausible(text):
            clean.add(text)
    glued = re.compile(rb"[a-z][a-z0-9]{2,60}")
    for match in glued.findall(elf):
        text = match.decode()
        if "-" not in text:
            continue
        for run in re.findall(r"[a-z][a-z0-9]*(?:-[a-z0-9]+)+", text):
            if plausible(run):
                clean.add(run)
    noise = ("utf-", "non-", "pre-", "sub-", "cross-", "event-cpi", "platform-tools", "read-only",
             "cross-device", "out-of", "in-progress")
    return sorted(seed for seed in clean if not seed.startswith(noise))


def discriminator(name: str) -> str:
    return hashlib.sha256(f"global:{name}".encode()).hexdigest()[:16]


def snake(name: str) -> str:
    return re.sub(r"(?<!^)(?=[A-Z])", "_", name).lower()


def program_identity(rpc: Rpc, program_id: str) -> dict:
    info = rpc.account(program_id)
    if not info:
        return {"program_id": program_id, "exists": False}
    raw = base64.b64decode(info["data"][0]) if info["data"][0] else b""
    identity = {
        "program_id": program_id,
        "exists": True,
        "owner": info["owner"],
        "lamports": info["lamports"],
        "executable": info.get("executable", False),
        "loader_tag": int.from_bytes(raw[:4], "little") if len(raw) >= 4 else None,
    }
    if identity["owner"] != UPGRADEABLE or identity["loader_tag"] != 2 or len(raw) < 36:
        identity["note"] = "not an upgradeable BPF program (builtin, immutable, or not deployed)"
        return identity
    program_data = b58encode(raw[4:36])
    identity["program_data"] = program_data
    head = rpc.account(program_data, slice_={"offset": 0, "length": 45})
    if head and head["data"][0]:
        header = base64.b64decode(head["data"][0])
        has_authority = header[12] == 1
        identity["last_deploy_slot"] = int.from_bytes(header[4:12], "little")
        identity["upgrade_authority"] = b58encode(header[13:45]) if has_authority else None
    identity["program_data_size"] = head.get("space") if head else None
    return identity


def fetch_elf(rpc: Rpc, program_data: str, size: int) -> bytes:
    buffer = b""
    offset = 0
    step = 131072
    while offset < size:
        chunk_info = rpc.account(program_data, slice_={"offset": offset, "length": min(step, size - offset)})
        if not chunk_info or not chunk_info["data"][0]:
            break
        chunk = base64.b64decode(chunk_info["data"][0])
        if not chunk:
            break
        buffer += chunk
        offset += len(chunk)
    if len(buffer) >= 45:
        has_authority = buffer[12] == 1
        return buffer[45 if has_authority else 13:]
    return buffer


def custody(rpc: Rpc, program_id: str, limit: int = 25) -> dict:
    """Every account the program owns, with the lamport totals that make a prize list."""
    try:
        rows = rpc.call("getProgramAccounts", [
            program_id,
            {"encoding": "base64", "dataSlice": {"offset": 0, "length": 8}, "withContext": False},
        ])
    except Exception as exc:  # noqa: BLE001 - providers disagree about this method
        return {"error": f"getProgramAccounts refused: {exc}"}
    if not isinstance(rows, list):
        return {"error": "unexpected getProgramAccounts shape"}
    total = sum(row["account"]["lamports"] for row in rows)
    rows.sort(key=lambda row: -row["account"]["lamports"])
    top = [{
        "address": row["pubkey"],
        "lamports": row["account"]["lamports"],
        "size": row["account"].get("space"),
        "discriminator": (base64.b64decode(row["account"]["data"][0])[:8].hex()
                          if row["account"]["data"][0] else None),
    } for row in rows[:limit]]
    sizes: dict[int, int] = {}
    for row in rows:
        size = row["account"].get("space") or 0
        sizes[size] = sizes.get(size, 0) + 1
    return {
        "account_count": len(rows),
        "total_lamports": total,
        "total_sol": round(total / 1e9, 4),
        "by_size": dict(sorted(sizes.items(), key=lambda item: -item[1])[:10]),
        "largest": top,
    }


MONEY_WORDS = ("withdraw", "claim", "sweep", "collect", "distribute", "close", "refund", "pay",
               "transfer", "buy", "sell", "swap", "deposit", "migrate", "burn", "crank", "reset")


def lane_plan(labels: list[str], has_custody: bool) -> list[dict]:
    """A coverage plan: one lane per value-moving surface, plus the classes that pay there."""
    lanes = []
    money = [name for name in labels if any(word in snake(name) for word in MONEY_WORDS)]
    privileged = [name for name in labels if any(word in snake(name) for word in
                                                ("admin", "update", "set", "init", "initialize", "toggle", "create"))]
    lanes.append({
        "lane": "A: instruction table and authority model",
        "owns": "every instruction above, classified: value-moving / privileged / view",
        "method": "recover account order by differential probing (the program names each failing account), "
                  "then ask of each money path: who signs, what binds the destination, recorded vs live balance",
        "classes": ["solana.missing-signer", "solana.account-confusion", "access.role-bypass"],
    })
    if money:
        lanes.append({
            "lane": "B: money-out paths",
            "owns": ", ".join(money[:12]),
            "method": "local validator with the deployed ELF; a control that succeeds when the account is correct",
            "classes": ["solana.pda-collision", "logic.accounting-error", "access.missing-modifier"],
        })
    if any("cpi" in name.lower() or "trigger" in name.lower() or "exec" in name.lower() for name in labels):
        lanes.append({
            "lane": "C: CPI surface",
            "owns": "instructions that invoke another program, especially any taking instruction bytes or an account list",
            "method": "substitute the program account; then substitute the inner instruction and its accounts",
            "classes": ["solana.cpi-signer", "access.callback-auth-missing"],
        })
    if privileged:
        lanes.append({
            "lane": "D: privileged surface as a confused deputy",
            "owns": ", ".join(privileged[:12]),
            "method": "whether the authority reads policy from a pinned account, and whether a keeper can be fed attacker bytes",
            "classes": ["access.role-bypass", "logic.invariant-broken"],
        })
    if has_custody:
        lanes.append({
            "lane": "E: custody accounting",
            "owns": "every account holding lamports or a WSOL ATA",
            "method": "gift assets into the venue and re-run the payout: recorded accumulator or live balance?",
            "classes": ["logic.accounting-error", "logic.invariant-broken"],
        })
    lanes.append({
        "lane": "F: composition",
        "owns": "everything that only appears when two instructions meet: close then revive, version drift across v1/v2/v3, "
                "token-2022 extensions, alternate quote mints, permissionless instructions that change state a privileged one trusts",
        "method": "pairwise, on a local clone; the classes below have all paid on live targets",
        "classes": ["solana.close-revival", "solana.type-cosplay", "logic.state-machine"],
    })
    return lanes


def survey(rpc: Rpc, program_id: str, dump_dir: str | None) -> dict:
    identity = program_identity(rpc, program_id)
    result = {"identity": identity}
    if not identity.get("exists"):
        return result

    elf = b""
    if identity.get("program_data") and identity.get("program_data_size"):
        elf = fetch_elf(rpc, identity["program_data"], identity["program_data_size"])
        identity["elf_size"] = len(elf)
        identity["elf_sha256"] = hashlib.sha256(elf).hexdigest()
        if dump_dir:
            os.makedirs(dump_dir, exist_ok=True)
            path = os.path.join(dump_dir, f"{program_id}.so")
            with open(path, "wb") as handle:
                handle.write(elf)
            result["elf_path"] = path

    labels = instruction_labels(elf) if elf else []
    result["instructions"] = [{"label": name, "instruction": snake(name), "discriminator": discriminator(snake(name))}
                              for name in labels]
    result["seeds"] = seed_literals(elf) if elf else []
    result["custody"] = custody(rpc, program_id)
    result["lanes"] = lane_plan(labels, result["custody"].get("total_sol", 0) > 0)
    return result


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("programs", nargs="+", help="program ids to map")
    parser.add_argument("--rpc", default="https://api.mainnet-beta.solana.com")
    parser.add_argument("--dump-dir", help="write each ELF here for tools/sbfdis")
    parser.add_argument("--json", metavar="PATH", help="write the full map here")
    args = parser.parse_args()

    rpc = Rpc(args.rpc)
    maps = []
    for program_id in args.programs:
        try:
            b58decode(program_id)
        except ValueError:
            print(f"skip {program_id}: not base58", file=sys.stderr)
            continue
        print(f"== {program_id}")
        try:
            survey_ = survey(rpc, program_id, args.dump_dir)
        except Exception as exc:  # noqa: BLE001 - a survey must not die on one program
            print(f"   failed: {exc}", file=sys.stderr)
            continue
        identity = survey_["identity"]
        if not identity.get("exists"):
            print("   not deployed")
            continue
        print(f"   elf {identity.get('elf_size', '?')} B  sha256 {str(identity.get('elf_sha256'))[:16]}…")
        print(f"   authority {identity.get('upgrade_authority')}  slot {identity.get('last_deploy_slot')}")
        labels = [row['label'] for row in survey_.get("instructions", [])]
        print(f"   instructions ({len(labels)}): {', '.join(labels[:18])}{' …' if len(labels) > 18 else ''}")
        held = survey_.get("custody", {})
        if "error" in held:
            print(f"   custody: {held['error']}")
        else:
            print(f"   custody: {held['account_count']} accounts, {held['total_sol']} SOL")
        print(f"   seeds: {', '.join(survey_.get('seeds', [])[:10])}")
        maps.append(survey_)

    if args.json:
        with open(args.json, "w", encoding="utf-8") as handle:
            json.dump(maps, handle, indent=2)
        print(f"\nwrote {args.json}")
    print("\nAssign lanes from the plan above, not from the vendor's docs.")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
