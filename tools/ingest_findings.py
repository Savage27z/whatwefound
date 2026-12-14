#!/usr/bin/env python3
"""Ingest the public 24k smart-contract audit-findings dataset into a compact,
queryable index and a per-class histogram.

Source: https://huggingface.co/datasets/Zaevlad/audit-findings-dataset
  rows: id, file_name, bug_title, bug_desc, bug_poc, bug_rec, bug_sev, bug_weight, bug_full
  (titles, descriptions, PoCs and recommendations from private audits and contests)

This does NOT create corpus records — a record needs a code-level root cause a
human or agent has read. It builds the discovery index that tells you which of
the 23k findings are worth promoting, and where each maps in the taxonomy.

  python3 tools/ingest_findings.py /path/to/buglist.csv
"""
import csv
import json
import os
import re
import sys
from collections import Counter

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))

# ordered: first match wins, so put specific shapes before generic ones
RULES = [
    ("reentrancy.read-only", r"read.only reentran|read.only|virtual_price"),
    ("reentrancy.cei-violation", r"re-?entran"),
    ("oracle.spot-reserve-manipulation", r"(spot|reserve|getReserves|slot0).*(price|manipulat)|price.*manipulat|flash.?loan.*price|manipulat.*(oracle|price|reserve)"),
    ("oracle.stale-price", r"stale|latestRoundData|updatedAt|answeredInRound|sequencer|heartbeat"),
    ("oracle.twap-window", r"twap|observation|observe\("),
    ("oracle.inflation-attack", r"inflation attack|first depositor|donat(e|ion).*(share|vault)|empty vault|share price.*(manipulat|infl)"),
    ("oracle.decimal-mismatch", r"decimals?[^.]{0,80}(mismatch|assum|hardcod|not|differ|scale)|scale factor|unit mismatch|different decimals|precision of (token|asset)"),
    ("oracle.cross-market-price", r"cross.market|cross.chain price|price divergence"),
    ("access.signature-replay", r"replay|nonce|signature.*(reuse|replay)|permit.*(replay|front)"),
    ("access.permit-frontrun", r"permit|eip-?2612|approve.*(race|front)"),
    ("access.unprotected-init", r"initializ|init.*(front.?run|unprotected|missing)|reinitializ"),
    ("access.delegatecall-injection", r"delegatecall|functionCall|arbitrary call|call injection|multicall.*(msg\.sender|msgSender)"),
    ("access.proxy-storage-collision", r"storage (slot|collision|layout)|proxy.*(slot|collision)"),
    ("access.upgrade-authorization", r"upgrad(e|eability).*(unauthor|missing|guard|without)|uups|proxyAdmin"),
    ("access.tx-origin", r"tx\.origin"),
    ("access.callback-auth-missing", r"callback.*(auth|not verified|unchecked|spoof)|flash.?loan callback|onFlashLoan|uniswapV3.*callback"),
    ("access.missing-modifier", r"(missing|no|without|lack).*(access control|modifier|authoriz|permission|owner check)|unauthori[sz]ed (call|access|withdraw|mint)|anyone can|publicly callable|missing onlyOwner"),
    ("access.role-bypass", r"(onlyRole|hasRole|role)[^.]{0,60}(missing|bypass|not check|wrong)|privilege escalation|permission[^.]{0,40}(bypass|missing|wrong)"),
    ("access.owner-takeover", r"owner(ship)?.*(takeover|hijack|steal)|takeover of (the )?protocol"),
    ("bridge.message-spoofing", r"cross.chain.*(spoof|forge|fake)|message.*(spoof|forge)|lzReceive|endpoint.*(auth|verify)|dvn"),
    ("bridge.message-replay", r"(cross.chain|bridge).*(replay|reuse)|message.*replay"),
    ("bridge.mint-authorization", r"bridge.*mint|mint.*(unauthor|without.*backing)|unbacked"),
    ("bridge.calldata-validation", r"bridge.*(calldata|payload|param).*(valid|check)|arbitrary (call|calldata).*(bridge|router)"),
    ("bridge.finality-assumption", r"finality|reorg|confirmation"),
    ("crypto.sig-verification-skip", r"signature.*(not verified|unchecked|bypass|empty|zero)|ecrecover.*0|isValidSignature"),
    ("crypto.ecdsa-malleability", r"malleab|low-s\b|\bs value\b|signature.*(v value|recover.*invalid)"),
    ("crypto.merkle-forgery", r"merkle|proof.*(forge|forg)|leaf"),
    ("crypto.zk-verifier-bug", r"zk|zero.knowledge|proof.*(soundness|verify)|circuit"),
    ("crypto.weak-randomness", r"random|blockhash|prevrandao|entropy"),
    ("crypto.domain-separation", r"abi\.encodePacked.*(hash|collision)|hash collision|domain separator"),
    ("logic.precision-rounding", r"round|precision|truncat|decimal loss|division.*(before|first)"),
    ("logic.reward-debt-mismatch", r"reward.*(debt|accru|per.?share)|masterchef|_updatePool|staking reward"),
    ("logic.share-price-manipulation", r"(share|exchange rate|pricePerShare|convertTo).*(manipulat|infl|wrong)"),
    ("logic.accounting-error", r"accounting|totalAssets|totalSupply.*mismatch|wrong (balance|variable|value)|incorrect.*(update|state)|internal balance"),
    ("logic.invariant-broken", r"invariant|k value|break.*(assumption|invariant)"),
    ("logic.integer-overflow", r"overflow|underflow|unchecked math|uint\d+.*(cast|truncat)"),
    ("logic.state-machine", r"state (machine|transition)|phase|epoch.*(not|wrong)|cooldown|twice|already"),
    ("logic.replay-duplicate", r"duplicate|executed twice|double.*(spend|count|claim)|idempot"),
    ("logic.off-by-one", r"off.by.one|boundary condition|inclusive range|exclusive range|wrong comparison|should be (greater|less|inclusive)"),
    ("logic.missing-slippage", r"slippage|minAmountOut|deadline|minOut|sanity check on output"),
    ("logic.fee-on-transfer", r"fee.on.transfer|rebasing|deflationary|balance.*(assume|actual received)"),
    ("logic.unchecked-return", r"unchecked.*(return|call)|return value.*(not|ignored)|safeTransfer.*(not|missing)"),
    ("logic.liquidation-logic", r"liquidat"),
    ("logic.collateral-valuation", r"collateral.*(value|factor|threshold|ltv)"),
    ("logic.bad-debt", r"bad debt|insolven"),
    ("logic.self-reference", r"self.referenc|own token.*collateral|recursive collateral"),
    ("flashloan.governance", r"flash.?loan.*(govern|vote|quorum)|governance.*flash"),
    ("flashloan.capital-amplification", r"flash.?loan"),
    ("mev.sandwich", r"sandwich|front.?run|back.?run|\bmev\b"),
    ("mev.liquidation-frontrun", r"liquidation.*(front|priority|grief)"),
    ("dos.unbounded-loop", r"unbounded|loop.*gas|array.*(length|grow).*(gas|dos)|out of gas"),
    ("dos.griefing", r"grief|dos|denial of service|block.*(withdraw|liquidat)|revert.*(loop|single)"),
    ("dos.forced-ether", r"selfdestruct.*force|forced (ether|balance)|address\(this\)\.balance"),
    ("infra.key-compromise", r"private key|key compromise|leaked key"),
    ("infra.supply-chain", r"dependency|supply chain|npm|package"),
    ("design.incentive-mismatch", r"incentive|game theor|economic"),
    ("design.auction-failure", r"auction"),
    ("design.liquidity-crisis", r"bank run|liquidity crisis|insolven"),
]


SEVMAP = [("critical", "critical"), ("crit", "critical"), ("high", "high"), ("major", "high"),
          ("medium", "medium"), ("low", "low"), ("minor", "low"), ("informational", "informational"),
          ("information", "informational"), ("info", "informational"), ("gas", "informational"),
          ("undetermined", "unknown"), ("no data", "unknown"), ("none", "unknown"),
          ("incompatib", "informational")]


def sev_norm(raw):
    s = (raw or "").strip().lower().split("\n")[0]
    for k, v in SEVMAP:
        if s.startswith(k) or k in s:
            return v
    return "unknown"


def classify(title, desc):
    blob = f"{title} {desc}".lower()
    for cls, rx in RULES:
        if re.search(rx, blob):
            return cls
    return None


def main():
    src = sys.argv[1] if len(sys.argv) > 1 else os.path.expanduser("~/buglist.csv")
    out = os.path.join(ROOT, "data/audit-findings-index.jsonl")
    n = 0
    by_class = Counter()
    sev = Counter()
    unmapped = 0
    with open(src, newline="", encoding="utf-8", errors="replace") as f, open(out, "w") as o:
        for row in csv.DictReader(f):
            title = (row.get("bug_title") or "").strip()
            desc = (row.get("bug_desc") or "").strip()
            poc = (row.get("bug_poc") or "").strip()
            rec = (row.get("bug_rec") or "").strip()
            s = sev_norm(row.get("bug_sev"))
            cls = classify(title, desc)
            if cls:
                by_class[cls] += 1
            else:
                unmapped += 1
            sev[s] += 1
            o.write(json.dumps({
                "src": "Zaevlad/audit-findings-dataset",
                "row": int(row["id"]),
                "file": row.get("file_name"),
                "title": title,
                "class_guess": cls,
                "severity": s,
                "desc": desc[:700],
                "has_poc": bool(poc),
                "has_rec": bool(rec),
                "weight": row.get("bug_weight"),
            }, ensure_ascii=False) + "\n")
            n += 1
    stats = {
        "rows": n,
        "unmapped": unmapped,
        "by_class": by_class.most_common(),
        "severity": sev.most_common(),
    }
    with open(os.path.join(ROOT, "data/audit-findings-stats.json"), "w") as f:
        json.dump(stats, f, indent=1)
    print(f"{n} findings indexed -> data/audit-findings-index.jsonl")
    print(f"unmapped to a class: {unmapped} ({unmapped/n:.1%})")
    print("severity:", dict(sev))
    print("top classes:")
    for c, k in by_class.most_common(20):
        print(f"  {k:6d}  {c}")


if __name__ == "__main__":
    main()
