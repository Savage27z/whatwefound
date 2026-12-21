#!/usr/bin/env python3
"""corpus.py - stdlib-only query CLI over an exploit/finding JSONL corpus.

Subcommands
    find   filter by class / chain / protocol / year / text (+ severity, impact, loss, tag)
    stats  corpus shape: counts by class, chain, protocol, severity, year; coverage gaps
    show   one record, fully rendered
    brief  compact study brief per attack class (root cause shapes, preconditions,
           detection questions, invariants, precedents) for the classes you are about to hunt
    check  validate every record against the corpus contract (used as the self-check)

No third-party imports. Python 3.9+.
"""

from __future__ import annotations

import argparse
import fnmatch
import json
import os
import re
import sys
import textwrap
from collections import Counter
from pathlib import Path

# --------------------------------------------------------------------------- contract

_FALLBACK_TAXONOMY = [
    "access.missing-modifier", "access.unprotected-init", "access.role-bypass",
    "access.owner-takeover", "access.signature-replay", "access.permit-frontrun",
    "access.delegatecall-injection", "access.proxy-storage-collision", "access.tx-origin",
    "access.callback-auth-missing", "access.upgrade-authorization",
    "oracle.spot-reserve-manipulation", "oracle.twap-window", "oracle.stale-price",
    "oracle.decimal-mismatch", "oracle.inflation-attack", "oracle.cross-market-price",
    "logic.invariant-broken", "logic.accounting-error", "logic.precision-rounding",
    "logic.reward-debt-mismatch", "logic.share-price-manipulation", "logic.unchecked-return",
    "logic.integer-overflow", "logic.state-machine", "logic.off-by-one",
    "logic.replay-duplicate", "logic.missing-slippage", "logic.fee-on-transfer",
    "logic.liquidation-logic", "logic.collateral-valuation", "logic.bad-debt",
    "logic.self-reference",
    "reentrancy.cei-violation", "reentrancy.cross-function", "reentrancy.read-only",
    "reentrancy.callback-hook",
    "flashloan.capital-amplification", "flashloan.governance",
    "bridge.message-replay", "bridge.message-spoofing", "bridge.mint-authorization",
    "bridge.validator-compromise", "bridge.finality-assumption", "bridge.calldata-validation",
    "crypto.ecdsa-malleability", "crypto.sig-verification-skip", "crypto.merkle-forgery",
    "crypto.zk-verifier-bug", "crypto.weak-randomness", "crypto.domain-separation",
    "mev.sandwich", "mev.liquidation-frontrun",
    "infra.key-compromise", "infra.multisig-compromise", "infra.supply-chain",
    "dos.unbounded-loop", "dos.griefing", "dos.forced-ether",
    "design.incentive-mismatch", "design.auction-failure", "design.liquidity-crisis",
    "ai.prompt-injection", "ai.tool-trust",
    "solana.missing-signer", "solana.account-confusion", "solana.pda-collision",
    "solana.duplicate-account", "solana.close-revival", "solana.cpi-signer",
    "solana.type-cosplay",
    "move.capability-leak", "move.resource-abuse",
    "cosmos.ibc-replay", "substrate.weight-fee",
    "btc.script-malleability", "btc.lightning-channel",
]


def _load_taxonomy():
    """The schema file is the taxonomy; the literal above is only a fallback.

    The hardcoded copy drifted and lost every web.* class, so `brief web.idor` claimed an
    id that 16 records use did not exist. Read the real file when it is next to us.
    """
    here = Path(__file__).resolve().parent
    for p in (here.parent / "schema" / "taxonomy.json", here.parent / "taxonomy.json"):
        if p.is_file():
            try:
                data = json.loads(p.read_text())
                classes = data["classes"] if isinstance(data, dict) and "classes" in data else data
                ids = [c["id"] if isinstance(c, dict) else str(c) for c in classes]
                if ids:
                    return ids
            except (ValueError, KeyError, TypeError):
                continue
    return _FALLBACK_TAXONOMY


TAXONOMY = _load_taxonomy()
TAXONOMY_SET = set(TAXONOMY)

CHAINS = {"ethereum", "bsc", "polygon", "arbitrum", "optimism", "base", "avalanche",
          "fantom", "gnosis", "linea", "scroll", "zksync", "blast", "mantle", "solana",
          "sui", "aptos", "cosmos", "polkadot", "bitcoin", "tron", "near", "starknet",
          "ton", "other", "off-chain"}
# Closed vocabulary in one place: schema/vocab.json. The literal is only a fallback, since
# this copy drifting from the file is how zk/token/options/web went missing before.
_PROTOCOLS_FALLBACK = {"lending", "dex", "amm", "perp", "options", "stablecoin", "bridge",
                       "vault", "yield", "staking", "oracle", "nft", "gaming", "governance",
                       "wallet", "infra", "restaking", "rwa", "launchpad", "insurance", "mev",
                       "token", "zk", "web", "other"}


def _load_protocols():
    for p in (Path(__file__).resolve().parent.parent / "schema" / "vocab.json",):
        if p.is_file():
            try:
                vals = json.loads(p.read_text()).get("protocol_type")
                if isinstance(vals, list) and vals:
                    return set(vals)
            except ValueError:
                pass
    return _PROTOCOLS_FALLBACK


PROTOCOLS = _load_protocols()
IMPACTS = {"loss-of-funds", "theft", "freeze", "insolvency", "governance-takeover",
           "mint-inflation", "dos", "data-leak", "privilege-escalation", "mev-leak",
           "no-impact"}
SEVERITIES = {"critical", "high", "medium", "low", "informational", "unknown"}
KINDS = {"incident", "finding"}
VERIFIED = {"ran", "compiled", "unverified", "not-applicable"}

# The schema file is the contract; this literal is the fallback when it is absent.
# They had drifted apart, so a record could pass one validator and fail the other.
REQUIRED_FALLBACK = ["id", "kind", "title", "date", "chain", "protocol_type", "attack_class",
                     "secondary_classes", "impact_class", "severity", "loss_usd", "root_cause",
                     "vulnerable_pattern", "preconditions", "attack_steps", "fix", "detection",
                     "replay", "references", "source", "confidence", "tags"]


def _load_required():
    here = Path(__file__).resolve().parent
    for p in (here.parent / "schema" / "exploit.schema.json",):
        if p.is_file():
            try:
                req = json.loads(p.read_text()).get("required")
                if isinstance(req, list) and req:
                    return list(req)
            except (ValueError, AttributeError):
                pass
    return REQUIRED_FALLBACK


REQUIRED = _load_required()
ID_RE = re.compile(r"^[a-z0-9]+(-[a-z0-9]+)+$")
DATE_RE = re.compile(r"^\d{4}-\d{2}(-\d{2})?$")

# One-line shape per class, used by `brief` when the corpus has no precedent yet.
CLASS_NOTES = {
    "access.missing-modifier": ("a value-moving function reachable by any caller: modifier on the wrong function, or check only on the wrapper", "Which function moves value, and what exactly gates it?"),
    "access.role-bypass": ("role check on the wrong role, or a grant path that lets a lesser role reach an admin selector", "Which role is required, and can a lesser role grant/borrow it?"),
    "access.permit-frontrun": ("permit() raced: the signature is visible in the mempool and a third party consumes it first", "Who can submit this signature, and what do they gain by submitting it?"),
    "access.tx-origin": ("auth on tx.origin instead of msg.sender, phishable via a contract the victim calls", "Can an intermediate contract make this check pass on the victim's behalf?"),
    "access.upgrade-authorization": ("upgradeTo/upgradeToAndCall reachable without the documented delay or quorum", "Who can change the implementation, and is there a timelock users can observe?"),
    "access.unprotected-init": ("initialize() without initializer guard, callable after deployment", "Can initialize() be called again, by whom?"),
    "access.owner-takeover": ("ownership transfer/renounce path leaves an unclaimed or zero owner that a re-init can take", "Who can become owner without the current owner's active step?"),
    "access.signature-replay": ("permit/meta-tx digest missing chainId, nonce or verifyingContract", "What binds this signature to this chain, this contract, this call?"),
    "access.delegatecall-injection": ("delegatecall to a caller-supplied target executes in the account's storage", "Who chooses the delegatecall target, and what can it overwrite?"),
    "access.proxy-storage-collision": ("implementation storage appended without a gap, overlapping the proxy's admin/slot", "Does the implementation's slot layout match the proxy's reserved slots?"),
    "access.callback-auth-missing": ("callback/upgrade hook trusts the caller without checking the pool/proxy that invoked it", "Does the callback verify msg.sender is the contract that started the flow?"),
    "oracle.spot-reserve-manipulation": ("price read from pool reserves / balanceOf, movable by one swap or one donation", "What is the cheapest single tx that moves this price, and what value does it unlock?"),
    "oracle.twap-window": ("TWAP window shorter than the cost-to-hold of a distortion", "How much capital, for how long, moves the TWAP by the needed delta?"),
    "oracle.stale-price": ("latestRoundData() with updatedAt/answeredInRound discarded, or a fallback to the last price", "What happens when the feed has not updated within its own heartbeat?"),
    "oracle.decimal-mismatch": ("1e18 assumed for an 8-decimal feed, or an inverted pair", "What are the feed's decimals, and is the pair the same direction the math assumes?"),
    "oracle.inflation-attack": ("exchange rate / share price inflated by direct transfer before a victim deposit", "Can a donation between deposit and withdraw change the rate in one tx?"),
    "oracle.cross-market-price": ("asset A priced by market B's state (or a perp marked by its own spot)", "Is the price used for X derived from a market whose participants can move X?"),
    "logic.invariant-broken": ("two counters that must move together, with one path that moves only one", "Which assertion does this path break, in one line of code?"),
    "logic.accounting-error": ("index/accumulator not updated on a branch (early return, partial repay, migration)", "Which writers of counter A also write counter B?"),
    "logic.precision-rounding": ("division before multiplication, or truncation in a payout direction", "What is one unit of rounding worth, and can it be looped?"),
    "logic.reward-debt-mismatch": ("rewardDebt updated on deposit but not on transfer/withdraw", "Where is rewardDebt written, and is every balance change covered?"),
    "logic.share-price-manipulation": ("totalAssets includes balanceOf; no dead shares or virtual offset", "Can the rate move between deposit and withdraw in a single tx?"),
    "logic.unchecked-return": ("transfer/transferFrom/call return ignored (non-reverting tokens, ERC20 false)", "Which external call's success is never checked?"),
    "logic.integer-overflow": ("unchecked subtraction of a user amount, or int256 cast of a large uint", "Can this subtraction go negative with attacker-chosen inputs?"),
    "logic.state-machine": ("status flag advanced before the external effect, or a transition reachable twice", "Can this state be revisited or skipped?"),
    "logic.off-by-one": ("<= vs < in a cap/epoch/index boundary", "Which boundary value is excluded but should be included (or vice versa)?"),
    "logic.replay-duplicate": ("no nonce/consumed flag, or the id omits a field that changes the effect", "What makes this action unique, and is that exact field in the id?"),
    "logic.missing-slippage": ("protocol-supplied swap with minOut=0 / no deadline", "Who supplies the bound, the user or the protocol?"),
    "logic.fee-on-transfer": ("amount credited from calldata instead of the balance delta", "Does the protocol credit more than it received?"),
    "logic.liquidation-logic": ("liquidate() without violator!=liquidator, no post-seize health check, or unclamped bonus", "Can the caller be both sides of the liquidation, and who eats the shortfall?"),
    "logic.collateral-valuation": ("collateral valued through a wrapper/LP/own-state derivation rather than independent legs", "What single action changes the collateral's value without a price change?"),
    "logic.bad-debt": ("loss recorded after the position is closed, or never recorded, so the shortfall is socialised silently", "Who holds the deficit after a liquidation at a gap price?"),
    "logic.self-reference": ("protocol accepts its own token/shares as collateral", "Can this protocol's own asset appear in its collateral set?"),
    "reentrancy.cei-violation": ("state written after an external call that can re-enter", "Which external call happens before the balance/share decrement?"),
    "reentrancy.cross-function": ("guard on one entry point, shared state mutated by another unguarded entry point", "Which functions share the state that this guarded function mutates?"),
    "reentrancy.read-only": ("a third contract reads a pool's price while the pool is mid-withdrawal (state not yet updated)", "Can the price read during a callback differ from the settled price?"),
    "reentrancy.callback-hook": ("ERC777/ERC1155/721 receive hook re-enters a mint/deposit before shares exist", "Which token callbacks can re-enter, and what is uninitialised at that point?"),
    "flashloan.capital-amplification": ("a check proportional to live balance rather than time-weighted holdings", "What value transfer depends on a balance acquired in the same tx?"),
    "flashloan.governance": ("vote weight from live balance, zero voting delay, instant execution", "Can a proposal be proposed, voted and executed inside one flashloan?"),
    "bridge.message-replay": ("message id omits chain id / recipient / nonce, or consumed flag written after the effect", "What is in the id, and is every executed field in it?"),
    "bridge.message-spoofing": ("a default (zero) root/guardian treated as valid, no per-message proof", "What does initialization write into the trusted set?"),
    "bridge.mint-authorization": ("destination mints on a relayer attestation that is not bound to a source lock", "What proves the source side actually locked these tokens?"),
    "bridge.validator-compromise": ("threshold set with effectively-single control, keys in hot infra", "How many keys must collude, and how are they stored?"),
    "bridge.finality-assumption": ("header accepted at 1 confirmation / pre-finality height", "At what depth is the source header considered final?"),
    "bridge.calldata-validation": ("executor performs arbitrary (address, bytes) from the message", "Can the message call the bridge's own admin functions?"),
    "crypto.ecdsa-malleability": ("no s <= n/2 check; signature reused under a second valid encoding", "Is the signature hashed into an id without normalising s?"),
    "crypto.sig-verification-skip": ("ecrecover result unchecked for address(0); caller-supplied sysvar/instruction account", "Can verification succeed with no real signer?"),
    "crypto.merkle-forgery": ("leaf not recomputed from (key, value), or empty proof valid", "Is the leaf hash derived from the value being trusted?"),
    "crypto.zk-verifier-bug": ("verifier accepts malformed proof encodings / unchecked public inputs", "Are all public inputs bound to the proof?"),
    "crypto.weak-randomness": ("blockhash/prevrandao/timestamp/gasleft in a payout decision", "Who can influence or grind this value?"),
    "crypto.domain-separation": ("EIP-712 domain omits chainId or verifyingContract", "Is the signing domain unique to this deployment?"),
    "mev.sandwich": ("protocol-executed swap with no user bound", "Does the protocol choose the price, or the user?"),
    "mev.liquidation-frontrun": ("first-come liquidation bonus with no auction", "Who captures the bonus, the keeper or the position owner?"),
    "infra.key-compromise": ("single key authorises unbounded value movement with no timelock", "What can one leaked key do, in one tx?"),
    "infra.multisig-compromise": ("threshold reached by keys that are effectively one operator's", "What is the effective (not nominal) threshold?"),
    "infra.supply-chain": ("front-end/dependency can request unbounded approvals", "What does the canonical UI ask users to sign?"),
    "dos.unbounded-loop": ("loop over a user-growable array in a state-updating path", "Who can grow this array, and what breaks when it is large?"),
    "dos.griefing": ("dust deposit or reverting receiver blocks a comparison/transfer", "Can 1 wei block this path for everyone?"),
    "dos.forced-ether": ("selfdestruct/coinbase forcing ETH breaks an exact-balance check", "Does any code use address(this).balance as accounting?"),
    "design.incentive-mismatch": ("reward farmable faster than it accrues (JIT stake, recursive leverage, seigniorage)", "What is the steady-state drain per block?"),
    "design.auction-failure": ("auction with no reserve/decay, or bidders can withdraw before settlement", "What does the auction do with zero bidders?"),
    "design.liquidity-crisis": ("reflexive collateral/redemption loop with no circuit breaker", "What single price move converts a depeg into insolvency?"),
    "ai.prompt-injection": ("agent treats retrieved content/tool output as instructions", "Which inputs are trusted as instructions?"),
    "ai.tool-trust": ("tool result auto-executed without scope/allowlist on the action", "What can a compromised tool result make the agent do?"),
    "solana.missing-signer": ("authority field read without is_signer", "Is every authority account constrained with is_signer?"),
    "solana.account-confusion": ("accounts of the same type without owner/mint/PDA constraints", "What stops me passing my own account in this slot?"),
    "solana.pda-collision": ("seeds not unique across domains (missing user/market discriminator)", "Can two different logical accounts derive the same PDA?"),
    "solana.duplicate-account": ("same account passed twice in one instruction, double-counted", "Are mut accounts asserted distinct?"),
    "solana.close-revival": ("closed account revived within the same tx", "Is the closed flag checked on every later use in the tx?"),
    "solana.cpi-signer": ("CPI signed with a PDA that the caller can substitute", "Which PDA signs, and can the caller choose it?"),
    "solana.type-cosplay": ("unchecked account type / discriminator allows a different account type", "Is the account discriminator validated?"),
    "move.capability-leak": ("Capability stored in a shared object or returned by a public function", "Who can obtain this capability without authorization?"),
    "move.resource-abuse": ("resource can be duplicated/wrapped without a store constraint", "Can this resource be copied or infinitely split?"),
    "cosmos.ibc-replay": ("packet/ack not bound to channel+sequence", "Is the packet commitment keyed by channel and sequence?"),
    "substrate.weight-fee": ("weight underestimated for a user-scalable path", "What is the worst-case weight of this extrinsic?"),
    "btc.script-malleability": ("signature encoding malleable, txid changes", "Does anything depend on the txid before confirmation?"),
    "btc.lightning-channel": ("commitment/revocation state machine gap", "Which state can be broadcast twice?"),
}

# class prefix -> playbook that owns the hunting questions
PLAYBOOK = {
    "oracle": "oracle-consumer",
    "bridge": "bridge-cross-chain",
    "solana": "wallet-infra",
    "move": "wallet-infra",
    "cosmos": "bridge-cross-chain",
    "substrate": "wallet-infra",
    "btc": "wallet-infra",
    "infra": "wallet-infra",
    "ai": "wallet-infra",
    "mev": "amm-dex",
    "design": "stablecoin",
    "access": "governance",
    "flashloan": "lending-cdp",
    "reentrancy": "vault-erc4626",
    "crypto": "bridge-cross-chain",
    "dos": "amm-dex",
    "logic": "lending-cdp",
}
CLASS_PLAYBOOK = {
    "access.permit-frontrun": "vault-erc4626",
    "access.signature-replay": "wallet-infra",
    "crypto.domain-separation": "wallet-infra",
    "crypto.weak-randomness": "nft-gaming",
    "logic.missing-slippage": "amm-dex",
    "logic.share-price-manipulation": "vault-erc4626",
    "reentrancy.read-only": "oracle-consumer",
    "solana.account-confusion": "bridge-cross-chain",
}
PROTOCOL_PLAYBOOK = {
    "lending": "lending-cdp", "stablecoin": "stablecoin", "dex": "amm-dex",
    "amm": "amm-dex", "perp": "perps", "bridge": "bridge-cross-chain",
    "vault": "vault-erc4626", "yield": "vault-erc4626", "staking": "staking-restaking",
    "restaking": "staking-restaking", "oracle": "oracle-consumer",
    "governance": "governance", "nft": "nft-gaming", "gaming": "nft-gaming",
    "wallet": "wallet-infra", "infra": "wallet-infra", "rwa": "rwa",
}


# --------------------------------------------------------------------------- corpus io

class CorpusError(Exception):
    pass


def resolve_corpus(explicit: str | None) -> tuple[Path, list[str]]:
    notes: list[str] = []
    if explicit:
        p = Path(explicit).expanduser()
        if not p.is_file():
            raise CorpusError(f"corpus not found: {p}")
        return p, notes

    env = os.environ.get("CORPUS_PATH")
    here = Path(__file__).resolve().parent
    candidates = []
    if env:
        candidates.append(Path(env).expanduser())
    candidates += [here.parent / "knowledge" / "records.jsonl",
                   here.parent / "records.jsonl", here.parent / "data" / "records.jsonl"]
    candidates += [Path.cwd() / "knowledge" / "records.jsonl",
                   Path.cwd() / "data" / "records.jsonl", Path.cwd() / "records.jsonl"]

    found = [c for c in candidates if c.is_file()]
    if not found:
        raise CorpusError(
            "no corpus found; pass --corpus PATH or set CORPUS_PATH. tried: "
            + ", ".join(str(c) for c in candidates)
        )
    if len({f.resolve() for f in found}) > 1:
        first = found[0]
        for other in found[1:]:
            if other.resolve() != first.resolve() and other.read_text(encoding="utf-8") != first.read_text(encoding="utf-8"):
                notes.append(f"corpus drift: {other} differs from {first}; using {first}")
                break
    return found[0], notes


def load(path: Path) -> tuple[list[dict], list[dict]]:
    records, errors = [], []
    with path.open("r", encoding="utf-8") as fh:
        for lineno, line in enumerate(fh, 1):
            line = line.strip()
            if not line:
                continue
            try:
                rec = json.loads(line)
            except json.JSONDecodeError as exc:
                errors.append({"line": lineno, "error": f"bad json: {exc}"})
                continue
            if not isinstance(rec, dict):
                errors.append({"line": lineno, "error": "not a json object"})
                continue
            rec["_line"] = lineno
            records.append(rec)
    return records, errors


# --------------------------------------------------------------------------- helpers

def loss_of(rec: dict) -> float:
    v = rec.get("loss_usd")
    return float(v) if isinstance(v, (int, float)) else 0.0


def fmt_usd(v: float | None) -> str:
    if v is None:
        return "unknown"
    if v == 0:
        return "$0"
    if v >= 1e9:
        return f"${v / 1e9:.2f}B"
    if v >= 1e6:
        return f"${v / 1e6:.1f}M"
    if v >= 1e3:
        return f"${v / 1e3:.0f}k"
    return f"${v:.0f}"


def as_list(v) -> list:
    if v is None:
        return []
    return v if isinstance(v, list) else [v]


def words(rec: dict) -> str:
    parts = [str(rec.get(k, "")) for k in ("id", "title", "root_cause", "vulnerable_pattern", "source")]
    parts += [str(t) for t in as_list(rec.get("tags"))]
    parts += [str(s) for s in as_list(rec.get("attack_steps"))]
    parts += [str(s) for s in as_list(rec.get("preconditions"))]
    return " ".join(parts).lower()


def class_matches(value: str, patterns: list[str]) -> bool:
    if not patterns:
        return True
    return any(fnmatch.fnmatchcase(value, p) for p in patterns)


def parse_patterns(raw: list[str] | None) -> list[str]:
    out: list[str] = []
    for item in raw or []:
        for part in str(item).split(","):
            part = part.strip().lower()
            if part:
                out.append(part if any(c in part for c in "*?") else part)
    return out


def year_ok(date: str, spec: str | None) -> bool:
    if not spec:
        return True
    y = int(str(date)[:4]) if str(date)[:4].isdigit() else -1
    for part in spec.split(","):
        part = part.strip()
        if not part:
            continue
        if part.startswith(">="):
            if y >= int(part[2:]):
                return True
        elif part.startswith("<="):
            if y <= int(part[2:]):
                return True
        elif "-" in part:
            lo, _, hi = part.partition("-")
            if int(lo) <= y <= int(hi):
                return True
        elif part.isdigit() and y == int(part):
            return True
    return False


def wrap(text: str, width: int = 96, indent: str = "  ", hang: str | None = None) -> str:
    return textwrap.fill(
        " ".join(str(text).split()),
        width=width,
        initial_indent=indent,
        subsequent_indent=indent if hang is None else hang,
    )


def table(rows: list[list[str]], headers: list[str]) -> str:
    widths = [len(h) for h in headers]
    for row in rows:
        for i, cell in enumerate(row):
            widths[i] = max(widths[i], len(cell))
    line = "  ".join(h.ljust(widths[i]) for i, h in enumerate(headers)).rstrip()
    out = [line, "  ".join("-" * widths[i] for i in range(len(headers))).rstrip()]
    for row in rows:
        out.append("  ".join(cell.ljust(widths[i]) for i, cell in enumerate(row)).rstrip())
    return "\n".join(out)


# --------------------------------------------------------------------------- commands

def cmd_find(records: list[dict], args) -> int:
    classes = parse_patterns(args.klass)
    chains = parse_patterns(args.chain)
    protos = parse_patterns(args.protocol)
    impacts = parse_patterns(args.impact)
    tags = parse_patterns(args.tag)
    severities = parse_patterns(args.severity)
    needles = [n.lower() for n in (args.text or "").split() if n]

    hits = []
    for rec in records:
        if classes and not any(class_matches(c, classes) for c in as_list(rec.get("attack_class")) + as_list(rec.get("secondary_classes"))):
            continue
        if chains and not any(class_matches(c, chains) for c in as_list(rec.get("chain"))):
            continue
        if protos and not any(class_matches(p, protos) for p in as_list(rec.get("protocol_type"))):
            continue
        if impacts and not any(class_matches(i, impacts) for i in as_list(rec.get("impact_class"))):
            continue
        if tags and not any(class_matches(t, tags) for t in as_list(rec.get("tags"))):
            continue
        if severities and not any(class_matches(s, severities) for s in [str(rec.get("severity", ""))]):
            continue
        if not year_ok(str(rec.get("date", "")), args.year):
            continue
        if args.min_loss is not None and loss_of(rec) < args.min_loss:
            continue
        if needles:
            hay = words(rec)
            if not all(n in hay for n in needles):
                continue
        hits.append(rec)

    key = (lambda r: (loss_of(r), str(r.get("date", "")))) if args.sort == "loss" else (lambda r: (str(r.get("date", "")), loss_of(r)))
    hits.sort(key=key, reverse=not args.ascending)
    total = len(hits)
    if args.limit:
        hits = hits[: args.limit]

    if args.json:
        print(json.dumps([{k: v for k, v in r.items() if k != "_line"} for r in hits], indent=2, ensure_ascii=False))
        return 0 if hits else 1

    if not hits:
        print("no matches", file=sys.stderr)
        return 1

    rows = []
    for r in hits:
        rows.append([
            str(r.get("id", "?")),
            str(r.get("date", "?")),
            str(r.get("attack_class", "?")),
            ",".join(as_list(r.get("chain")))[:18] or "-",
            fmt_usd(r.get("loss_usd")),
            str(r.get("severity", "?")),
        ])
    print(table(rows, ["id", "date", "attack_class", "chain", "loss", "severity"]))
    shown = len(hits)
    suffix = "" if shown == total else f" (showing {shown} of {total})"
    print(f"\n{shown} record(s){suffix}; total reported loss {fmt_usd(sum(loss_of(r) for r in hits))}")
    return 0


def cmd_stats(records: list[dict], args) -> int:
    if not records:
        print("corpus is empty", file=sys.stderr)
        return 1

    by_class = Counter(str(r.get("attack_class", "?")) for r in records)
    by_chain = Counter(c for r in records for c in as_list(r.get("chain")) or ["?"])
    by_proto = Counter(p for r in records for p in as_list(r.get("protocol_type")) or ["?"])
    by_sev = Counter(str(r.get("severity", "?")) for r in records)
    by_year = Counter(str(r.get("date", "?"))[:4] for r in records)
    loss_by_class: dict[str, float] = {}
    for r in records:
        k = str(r.get("attack_class", "?"))
        loss_by_class[k] = loss_by_class.get(k, 0.0) + loss_of(r)

    dates = sorted(str(r.get("date", "")) for r in records if r.get("date"))
    total_loss = sum(loss_of(r) for r in records)
    gaps = [c for c in TAXONOMY if c not in by_class]
    unknown = [r.get("id") for r in records if str(r.get("attack_class")) not in TAXONOMY_SET]

    payload = {
        "records": len(records),
        "by_kind": dict(Counter(str(r.get("kind", "?")) for r in records)),
        "by_attack_class": dict(by_class),
        "by_chain": dict(by_chain),
        "by_protocol_type": dict(by_proto),
        "by_severity": dict(by_sev),
        "by_year": dict(sorted(by_year.items())),
        "loss_usd_by_class": loss_by_class,
        "total_loss_usd": total_loss,
        "date_range": [dates[0], dates[-1]] if dates else [],
        "taxonomy_coverage": {"covered": len(by_class), "total": len(TAXONOMY), "gaps": gaps},
        "class_outside_taxonomy": unknown,
    }
    if args.json:
        print(json.dumps(payload, indent=2, ensure_ascii=False))
        return 0

    print(f"records: {len(records)}  ({payload['by_kind']})")
    if dates:
        print(f"date range: {dates[0]} .. {dates[-1]}")
    print(f"reported loss: {fmt_usd(total_loss)} (sum of loss_usd; unknown amounts excluded)")
    print()

    rows = [[c, str(n), fmt_usd(loss_by_class.get(c, 0.0))] for c, n in by_class.most_common()]
    print("by attack_class")
    print(table(rows, ["class", "n", "loss"]))
    print()

    def block(title: str, counter: Counter) -> None:
        print(title)
        print(table([[k, str(v)] for k, v in counter.most_common()], ["value", "n"]))
        print()

    block("by chain", by_chain)
    block("by protocol_type", by_proto)
    block("by severity", by_sev)
    block("by year", Counter(dict(sorted(by_year.items()))))

    print(f"taxonomy coverage: {len(by_class)}/{len(TAXONOMY)} classes have at least one record")
    if gaps:
        print(wrap("no records yet: " + ", ".join(gaps), indent="  "))
    if unknown:
        print(f"WARNING: records with a class outside the taxonomy: {unknown}")
    return 0


def find_by_id(records: list[dict], needle: str) -> list[dict]:
    exact = [r for r in records if r.get("id") == needle]
    if exact:
        return exact
    return [r for r in records if needle.lower() in str(r.get("id", "")).lower()]


def cmd_show(records: list[dict], args) -> int:
    hits = find_by_id(records, args.id)
    if not hits:
        print(f"no record with id {args.id!r}", file=sys.stderr)
        return 1
    if len(hits) > 1:
        print(f"ambiguous id; candidates: {[h.get('id') for h in hits]}", file=sys.stderr)
        return 2
    rec = hits[0]
    if args.json:
        print(json.dumps({k: v for k, v in rec.items() if k != "_line"}, indent=2, ensure_ascii=False))
        return 0

    print(f"{rec.get('id')}")
    print("=" * min(96, max(20, len(str(rec.get('id'))))))
    print(f"title        {rec.get('title')}")
    print(f"date         {rec.get('date')}    kind: {rec.get('kind')}    severity: {rec.get('severity')}")
    print(f"chain        {', '.join(as_list(rec.get('chain'))) or '-'}")
    print(f"protocol     {', '.join(as_list(rec.get('protocol_type'))) or '-'}")
    print(f"class        {rec.get('attack_class')}")
    if as_list(rec.get("secondary_classes")):
        print(f"secondary    {', '.join(as_list(rec.get('secondary_classes')))}")
    print(f"impact       {', '.join(as_list(rec.get('impact_class'))) or '-'}")
    print(f"loss         {fmt_usd(rec.get('loss_usd'))}")
    print()
    print("ROOT CAUSE")
    print(wrap(rec.get("root_cause", "")))
    print()
    print("VULNERABLE PATTERN")
    for line in str(rec.get("vulnerable_pattern", "")).splitlines():
        print("  " + line)
    print()
    for label, key in (("PRECONDITIONS", "preconditions"), ("ATTACK STEPS", "attack_steps")):
        print(label)
        for i, step in enumerate(as_list(rec.get(key)), 1):
            if key == "attack_steps":
                mark = f"  {i}. "
                print(wrap(step, indent=mark, hang=" " * len(mark)))
            else:
                print(wrap(step, indent="  - ", hang="    "))
        print()
    print("FIX")
    print(wrap(rec.get("fix", "")))
    print()
    det = rec.get("detection") or {}
    print("DETECTION")
    for sub in ("code_signals", "grep", "invariants", "questions"):
        items = as_list(det.get(sub))
        if items:
            print(f"  {sub}:")
            for item in items:
                print(wrap(item, indent="    - ", hang="      "))
    print()
    rep = rec.get("replay") or {}
    print("REPLAY")
    print(f"  available={rep.get('available')}  verified={rep.get('verified')}  chain={rep.get('chain')}")
    for key in ("repo", "path", "test", "block", "notes"):
        if rep.get(key):
            print(wrap(f"{key}: {rep[key]}", indent="  "))
    print()
    print("REFERENCES")
    for ref in as_list(rec.get("references")):
        print(f"  {ref}")
    print()
    print(f"source: {rec.get('source')}    confidence: {rec.get('confidence')}")
    print(f"tags: {', '.join(as_list(rec.get('tags'))) or '-'}")
    return 0


def cmd_brief(records: list[dict], args) -> int:
    wanted: list[str] = []
    for raw in args.classes:
        for part in raw.split(","):
            part = part.strip()
            if part:
                wanted.append(part if part in TAXONOMY_SET else part.lower())
    if not wanted:
        print("usage: brief <class-id> [class-id ...]", file=sys.stderr)
        return 2

    unknown = [c for c in wanted if c not in TAXONOMY_SET]
    if unknown:
        print(f"not in taxonomy: {unknown}", file=sys.stderr)
        print("run with --list to see valid ids", file=sys.stderr)
        return 2

    if args.json:
        out = {}
        for cls in wanted:
            out[cls] = _brief_payload(records, cls, as_list(records and []))
        print(json.dumps(out, indent=2, ensure_ascii=False))
        return 0

    for idx, cls in enumerate(wanted):
        if idx:
            print("\n" + "-" * 96 + "\n")
        _print_brief(records, cls)
    return 0


def _class_records(records: list[dict], cls: str) -> list[dict]:
    hits = [r for r in records if r.get("attack_class") == cls or cls in as_list(r.get("secondary_classes"))]
    hits.sort(key=lambda r: (loss_of(r), str(r.get("date", ""))), reverse=True)
    return hits


def _dedupe(items: list[str], limit: int) -> list[str]:
    seen, out = set(), []
    for item in items:
        key = " ".join(str(item).split()).lower()[:120]
        if key and key not in seen:
            seen.add(key)
            out.append(" ".join(str(item).split()))
        if len(out) >= limit:
            break
    return out


def _clip(text: str, limit: int = 400) -> str:
    text = " ".join(str(text).split())
    if len(text) <= limit:
        return text
    cut = text[:limit].rstrip()
    dot = cut.rfind(". ")
    return (cut[: dot + 1] if dot > limit // 2 else cut + " ...")


def _brief_payload(records: list[dict], cls: str, _extra) -> dict:
    hits = _class_records(records, cls)
    shape, question = CLASS_NOTES.get(cls, ("(no corpus note)", "What state does this class move, and who can move it?"))
    det = [r.get("detection") or {} for r in hits]
    playbook = _playbook_for(cls, hits)
    return {
        "class": cls,
        "shape": shape,
        "first_question": question,
        "records": len(hits),
        "loss_usd": sum(loss_of(r) for r in hits),
        "playbook": playbook,
        "root_causes": [_clip(r.get("root_cause", "")) for r in hits],
        "preconditions": _dedupe([str(p) for d in hits for p in as_list(d.get("preconditions"))], 10),
        "grep": _dedupe([str(g) for d in det for g in as_list(d.get("grep"))], 15),
        "questions": _dedupe([str(q) for d in det for q in as_list(d.get("questions"))], 12),
        "invariants": _dedupe([str(i) for d in det for i in as_list(d.get("invariants"))], 10),
        "precedents": [
            {"id": r.get("id"), "date": r.get("date"), "chain": as_list(r.get("chain")),
             "loss_usd": r.get("loss_usd"), "title": r.get("title")}
            for r in hits[:6]
        ],
    }


def _playbook_for(cls: str, hits: list[dict]) -> str:
    for r in hits:
        for p in as_list(r.get("protocol_type")):
            if p in PROTOCOL_PLAYBOOK:
                return PROTOCOL_PLAYBOOK[p]
    if cls in CLASS_PLAYBOOK:
        return CLASS_PLAYBOOK[cls]
    return PLAYBOOK.get(cls.split(".")[0], "attack-trees")


def _print_brief(records: list[dict], cls: str) -> None:
    payload = _brief_payload(records, cls, [])
    head = f"{cls}"
    stats = f"{payload['records']} record(s), {fmt_usd(payload['loss_usd'])} reported" if payload["records"] else "no corpus precedent"
    print(f"{head}   [{stats}]")
    print(f"playbook: manual/{payload['playbook']}.md")
    print()
    print("WHAT BREAKS")
    print(wrap(payload["shape"], indent="  "))
    print(wrap(f"first question: {payload['first_question']}", indent="  ", hang="                  "))
    print()

    if payload["root_causes"]:
        print("ROOT CAUSE SHAPES (corpus)")
        for rc in payload["root_causes"][:4]:
            print(wrap(rc, width=110, indent="  - ", hang="    "))
        print()

    if payload["preconditions"]:
        print("PRECONDITIONS TO CONFIRM IN THE TARGET")
        for p in payload["preconditions"][:8]:
            print(wrap(p, indent="  - ", hang="    "))
        print()

    if payload["grep"]:
        print("START HERE (grep / code signals)")
        for g in payload["grep"][:12]:
            print(f"    {g}")
        print()

    if payload["questions"]:
        print("DETECTION QUESTIONS")
        for i, q in enumerate(payload["questions"][:10], 1):
            mark = f"  {i}. "
            print(wrap(q, indent=mark, hang=" " * len(mark)))
        print()

    if payload["invariants"]:
        print("INVARIANTS TO ASSERT")
        for inv in payload["invariants"][:8]:
            print(wrap(inv, indent="  - ", hang="    "))
        print()

    if payload["precedents"]:
        print("PRECEDENTS")
        rows = [[p["id"] or "?", str(p["date"] or "?"), ",".join(p["chain"]) or "-",
                 fmt_usd(p["loss_usd"]), (p["title"] or "")[:60]] for p in payload["precedents"]]
        print(table(rows, ["id", "date", "chain", "loss", "title"]))
    else:
        print(wrap("No record for this class yet. Use the shape above; if you find an instance, add it "
                   "to the corpus so the next agent starts from evidence."))


def cmd_list(args) -> int:
    rows = [[c, CLASS_NOTES.get(c, ("", ""))[0][:88]] for c in TAXONOMY]
    print(table(rows, ["class", "shape"]))
    print(f"\n{len(TAXONOMY)} classes")
    return 0


# --------------------------------------------------------------------------- check

def validate_record(rec: dict) -> list[str]:
    problems: list[str] = []
    if not isinstance(rec, dict):
        return ["record is not an object"]

    for key in REQUIRED:
        if key not in rec:
            problems.append(f"missing key {key!r}")

    for key in ("id", "kind", "title", "date", "attack_class", "root_cause",
                "vulnerable_pattern", "fix", "source", "confidence"):
        if not isinstance(rec.get(key), str) or not rec.get(key, "").strip():
            problems.append(f"{key} must be a non-empty string")

    rid = str(rec.get("id", ""))
    if not ID_RE.match(rid):
        problems.append(f"id {rid!r} must be lowercase a-z0-9 with hyphens only")
    if not (6 <= len(rid) <= 90):
        problems.append(f"id length {len(rid)} outside 6..90")
    if not DATE_RE.match(str(rec.get("date", ""))):
        problems.append(f"date {rec.get('date')!r} must be YYYY-MM or YYYY-MM-DD")
    if rec.get("kind") not in KINDS:
        problems.append(f"kind {rec.get('kind')!r} not in {sorted(KINDS)}")
    if rec.get("attack_class") not in TAXONOMY_SET:
        problems.append(f"attack_class {rec.get('attack_class')!r} not in taxonomy")
    if rec.get("severity") not in SEVERITIES:
        problems.append(f"severity {rec.get('severity')!r} not in {sorted(SEVERITIES)}")
    if rec.get("confidence") not in {"high", "medium", "low"}:
        problems.append(f"confidence {rec.get('confidence')!r} not in high/medium/low")

    for key, allowed in (("chain", CHAINS), ("protocol_type", PROTOCOLS), ("impact_class", IMPACTS)):
        vals = rec.get(key)
        if not isinstance(vals, list) or not vals:
            problems.append(f"{key} must be a non-empty array")
            continue
        bad = [v for v in vals if v not in allowed]
        if bad:
            problems.append(f"{key} has values outside the allowed set: {bad}")
    for v in as_list(rec.get("secondary_classes")):
        if v not in TAXONOMY_SET:
            problems.append(f"secondary_classes value {v!r} not in taxonomy")

    if not isinstance(rec.get("loss_usd"), (int, float)) and rec.get("loss_usd") is not None:
        problems.append("loss_usd must be a number or null")
    if len(str(rec.get("root_cause", ""))) < 80:
        problems.append(f"root_cause is {len(str(rec.get('root_cause', '')))} chars, needs >= 80")
    if len(as_list(rec.get("preconditions"))) < 1:
        problems.append("preconditions needs >= 1 entry")
    if len(as_list(rec.get("attack_steps"))) < 2:
        problems.append("attack_steps needs >= 2 entries")

    det = rec.get("detection")
    if not isinstance(det, dict):
        problems.append("detection must be an object")
    else:
        for sub in ("code_signals", "grep", "invariants", "questions"):
            if not isinstance(det.get(sub), list):
                problems.append(f"detection.{sub} must be an array")
        for sub in ("code_signals", "questions"):
            if not as_list(det.get(sub)):
                problems.append(f"detection.{sub} must be non-empty")

    replay = rec.get("replay")
    if not isinstance(replay, dict):
        problems.append("replay must be an object")
    else:
        if not isinstance(replay.get("available"), bool):
            problems.append("replay.available must be a bool")
        if replay.get("verified") not in VERIFIED:
            problems.append(f"replay.verified {replay.get('verified')!r} not in {sorted(VERIFIED)}")

    refs = rec.get("references")
    if not isinstance(refs, list) or not refs:
        problems.append("references must be a non-empty array")
    else:
        for ref in refs:
            if not (isinstance(ref, str) and ref.startswith("http")):
                problems.append(f"reference {ref!r} is not an http(s) URL")

    if not isinstance(rec.get("tags"), list) or not rec.get("tags"):
        problems.append("tags must be a non-empty array")
    return problems


def cmd_check(records: list[dict], args, parse_errors: list[dict]) -> int:
    failures = 0
    for err in parse_errors:
        print(f"L{err['line']}: {err['error']}")
        failures += 1
    seen: dict[str, int] = {}
    for rec in records:
        problems = validate_record(rec)
        rid = str(rec.get("id", "<no id>"))
        if rid in seen:
            problems.append(f"duplicate id (also on line {seen[rid]})")
        else:
            seen[rid] = rec.get("_line", 0)
        if problems:
            failures += 1
            print(f"FAIL {rid} (line {rec.get('_line')})")
            for p in problems:
                print(f"     - {p}")

    # A retraction must point at a record that exists: the corpus is append-only, so a
    # disproven record is corrected by a later record naming it, never by editing history.
    ids = {str(r.get("id")) for r in records}
    for rec in records:
        declared = rec.get("retracts") or []
        if declared and not isinstance(declared, list):
            failures += 1
            print(f"FAIL {rec.get('id')}: retracts must be a list of record ids")
            continue
        for target in declared:
            if str(target) not in ids:
                failures += 1
                print(f"FAIL {rec.get('id')}: retracts missing record {target!r}")
            elif str(target) == str(rec.get("id")):
                failures += 1
                print(f"FAIL {rec.get('id')}: retracts itself")

    counts = Counter(str(r.get("attack_class")) for r in records)
    print()
    print(f"records: {len(records)}   failures: {failures}")
    print("per attack_class:")
    for cls, n in sorted(counts.items()):
        print(f"  {n:4d}  {cls}")
    print()
    print("PASS" if failures == 0 else "FAILED")
    return 0 if failures == 0 else 1


# --------------------------------------------------------------------------- main

def build_parser() -> argparse.ArgumentParser:
    p = argparse.ArgumentParser(
        prog="corpus.py",
        description="Query the exploit/finding corpus (stdlib only).",
        formatter_class=argparse.RawDescriptionHelpFormatter,
        epilog=textwrap.dedent("""\
            examples
              corpus.py stats
              corpus.py find --class oracle.* --year 2022-2024
              corpus.py find --text "share price" --min-loss 1000000
              corpus.py show evm-2023-03-euler-donate-to-reserves-self-liquidation
              corpus.py brief logic.liquidation-logic oracle.spot-reserve-manipulation
              corpus.py check --corpus ../records.jsonl
            """),
    )
    p.add_argument("--corpus", help="path to records.jsonl (default: auto-discover)")
    sub = p.add_subparsers(dest="cmd", required=True)

    def add_corpus(parser):
        # also accepted after the subcommand; SUPPRESS keeps the global value intact
        parser.add_argument("--corpus", default=argparse.SUPPRESS, help="path to records.jsonl")
        return parser

    f = add_corpus(sub.add_parser("find", help="filter records"))
    f.add_argument("--class", dest="klass", action="append", help="attack class (glob ok, repeatable, comma-separated)")
    f.add_argument("--chain", action="append")
    f.add_argument("--protocol", action="append")
    f.add_argument("--year", help="2024 | 2020-2022 | >=2023 | comma list")
    f.add_argument("--text", help="all words must appear in id/title/root_cause/steps/tags")
    f.add_argument("--impact", action="append")
    f.add_argument("--severity", action="append")
    f.add_argument("--tag", action="append")
    f.add_argument("--min-loss", type=float, dest="min_loss")
    f.add_argument("--sort", choices=["loss", "date"], default="loss")
    f.add_argument("--ascending", action="store_true")
    f.add_argument("--limit", type=int, default=50)
    f.add_argument("--json", action="store_true")
    f.set_defaults(func=cmd_find)

    s = add_corpus(sub.add_parser("stats", help="corpus shape and coverage"))
    s.add_argument("--json", action="store_true")
    s.set_defaults(func=cmd_stats)

    sh = add_corpus(sub.add_parser("show", help="render one record"))
    sh.add_argument("id")
    sh.add_argument("--json", action="store_true")
    sh.set_defaults(func=cmd_show)

    b = add_corpus(sub.add_parser("brief", help="study brief for attack classes"))
    b.add_argument("classes", nargs="+")
    b.add_argument("--json", action="store_true")
    b.set_defaults(func=cmd_brief)

    add_corpus(sub.add_parser("list", help="all taxonomy ids with a one-line shape")).set_defaults(func=lambda _records, a: cmd_list(a))

    c = add_corpus(sub.add_parser("check", help="validate the corpus against the contract"))
    c.set_defaults(func=cmd_check)
    return p


def main(argv: list[str] | None = None) -> int:
    args = build_parser().parse_args(argv)
    try:
        path, notes = resolve_corpus(getattr(args, "corpus", None))
    except CorpusError as exc:
        print(f"error: {exc}", file=sys.stderr)
        return 2
    for note in notes:
        print(f"note: {note}", file=sys.stderr)

    records, errors = load(path)
    if errors and args.cmd != "check":
        for err in errors:
            print(f"warning: line {err['line']}: {err['error']}", file=sys.stderr)
    if args.cmd != "check":
        print(f"# corpus: {path} ({len(records)} records)", file=sys.stderr)

    if args.cmd == "check":
        return cmd_check(records, args, errors)
    return args.func(records, args)


if __name__ == "__main__":
    sys.exit(main())
