#!/usr/bin/env python3
"""Self-check records.jsonl and manifest.json against the output contract."""
import json, os, sys

ROOT = os.path.dirname(os.path.abspath(__file__))
REC = os.path.join(ROOT, "..", "records.jsonl")

CHAIN = set("ethereum bsc polygon arbitrum optimism base avalanche fantom gnosis linea scroll zksync blast mantle solana sui aptos cosmos polkadot bitcoin tron near starknet ton other off-chain".split())
IMPACT = set("loss-of-funds theft freeze insolvency governance-takeover mint-inflation dos data-leak privilege-escalation mev-leak no-impact".split())
PROTO = set("lending dex amm perp stablecoin bridge vault yield staking oracle nft gaming governance wallet infra restaking rwa launchpad insurance mev other".split())
TAX = set("""access.missing-modifier access.unprotected-init access.role-bypass access.owner-takeover access.signature-replay access.permit-frontrun access.delegatecall-injection access.proxy-storage-collision access.tx-origin access.callback-auth-missing access.upgrade-authorization oracle.spot-reserve-manipulation oracle.twap-window oracle.stale-price oracle.decimal-mismatch oracle.inflation-attack oracle.cross-market-price logic.invariant-broken logic.accounting-error logic.precision-rounding logic.reward-debt-mismatch logic.share-price-manipulation logic.unchecked-return logic.integer-overflow logic.state-machine logic.off-by-one logic.replay-duplicate logic.missing-slippage logic.fee-on-transfer logic.liquidation-logic logic.collateral-valuation logic.bad-debt logic.self-reference reentrancy.cei-violation reentrancy.cross-function reentrancy.read-only reentrancy.callback-hook flashloan.capital-amplification flashloan.governance bridge.message-replay bridge.message-spoofing bridge.mint-authorization bridge.validator-compromise bridge.finality-assumption bridge.calldata-validation crypto.ecdsa-malleability crypto.sig-verification-skip crypto.merkle-forgery crypto.zk-verifier-bug crypto.weak-randomness crypto.domain-separation mev.sandwich mev.liquidation-frontrun mev.jit-liquidity mev.oev mev.time-bandit infra.key-compromise infra.multisig-compromise infra.supply-chain dos.unbounded-loop dos.griefing dos.forced-ether design.incentive-mismatch design.auction-failure design.liquidity-crisis ai.prompt-injection ai.tool-trust solana.missing-signer solana.account-confusion solana.pda-collision solana.duplicate-account solana.close-revival solana.cpi-signer solana.type-cosplay move.capability-leak move.resource-abuse move.arithmetic move.visibility move.hot-potato move.upgrade-cap cosmos.ibc-replay substrate.weight-fee btc.script-malleability btc.lightning-channel web.idor web.ssrf web.jwt web.oauth web.graphql web.business-logic web.race-condition web.subdomain-takeover web.cloud-storage-exposure web.leaked-credentials web.path-traversal web.crlf-header-injection web.cache-poisoning web.request-smuggling web.ssti web.deserialization web.file-upload web.mass-assignment web.authz-confusion web.otp-bypass web.password-reset web.session-fixation web.host-header-injection""".split())

REQUIRED = "id kind title date chain protocol_type attack_class secondary_classes impact_class severity loss_usd root_cause vulnerable_pattern preconditions attack_steps fix detection replay references source confidence tags".split()
DET = "code_signals grep invariants questions".split()
REP = "available repo path test block chain verified notes".split()

errors = []
ids = set()
lines = [json.loads(l) for l in open(REC) if l.strip()]

for r in lines:
    rid = r.get("id", "?")
    if rid in ids:
        errors.append(f"duplicate id {rid}")
    ids.add(rid)
    for k in REQUIRED:
        if k not in r:
            errors.append(f"{rid}: missing {k}")
    if r.get("kind") not in ("incident", "finding"):
        errors.append(f"{rid}: bad kind {r.get('kind')}")
    if not isinstance(r.get("date"), str) or len(r.get("date", "")) < 10:
        errors.append(f"{rid}: bad date")
    if not isinstance(r.get("chain"), list) or not r["chain"] or not set(r["chain"]) <= CHAIN:
        errors.append(f"{rid}: chain not array/enum {r.get('chain')}")
    if not isinstance(r.get("protocol_type"), list) or not set(r["protocol_type"]) <= PROTO:
        errors.append(f"{rid}: protocol_type {r.get('protocol_type')}")
    if r.get("attack_class") not in TAX:
        errors.append(f"{rid}: attack_class not in taxonomy {r.get('attack_class')}")
    if not set(r.get("secondary_classes", [])) <= TAX:
        errors.append(f"{rid}: secondary not in taxonomy {r.get('secondary_classes')}")
    if not isinstance(r.get("impact_class"), list) or not set(r["impact_class"]) <= IMPACT:
        errors.append(f"{rid}: impact_class {r.get('impact_class')}")
    if not (isinstance(r.get("loss_usd"), (int, float)) or r.get("loss_usd") is None):
        errors.append(f"{rid}: loss_usd type")
    if len(r.get("root_cause", "")) < 80:
        errors.append(f"{rid}: root_cause < 80 chars")
    if len(r.get("preconditions", [])) < 1:
        errors.append(f"{rid}: preconditions < 1")
    if len(r.get("attack_steps", [])) < 2:
        errors.append(f"{rid}: attack_steps < 2")
    d = r.get("detection", {})
    for k in DET:
        if not isinstance(d.get(k), list):
            errors.append(f"{rid}: detection.{k} not list")
    rp = r.get("replay", {})
    for k in REP:
        if k not in rp:
            errors.append(f"{rid}: replay.{k} missing")
    if not isinstance(rp.get("available"), bool):
        errors.append(f"{rid}: replay.available not bool")
    if rp.get("verified") not in ("ran", "compiled", "unverified", "not-applicable"):
        errors.append(f"{rid}: replay.verified {rp.get('verified')}")
    refs = r.get("references", [])
    if not refs or not all(isinstance(u, str) and u.startswith("https://") for u in refs):
        errors.append(f"{rid}: references must be >=1 https URL")

# manifest checks
man = json.load(open(os.path.join(ROOT, "manifest.json")))
for e in man:
    for k in ("id", "path", "label", "class", "fix_commit_or_ref", "notes"):
        if k not in e:
            errors.append(f"manifest {e.get('id')}: missing {k}")
    if e["label"] not in ("vulnerable", "safe"):
        errors.append(f"manifest {e['id']}: label {e['label']}")
    if not os.path.isdir(os.path.join(ROOT, e["path"])):
        errors.append(f"manifest {e['id']}: path missing {e['path']}")

# coverage: 20 distinct classes across vulnerable cases
vclasses = {e["class"] for e in man if e["label"] == "vulnerable"}
if len(vclasses) != 20:
    errors.append(f"expected 20 distinct vulnerable classes, got {len(vclasses)}")
if len({e["id"] for e in man if e["label"] == "vulnerable"}) != 20:
    errors.append("expected 20 vulnerable manifest ids")
if len({e["id"] for e in man if e["label"] == "safe"}) != 20:
    errors.append("expected 20 safe manifest ids")

if errors:
    print(f"FAIL ({len(errors)} problems)")
    for e in errors[:50]:
        print(" -", e)
    sys.exit(1)
print(f"OK: {len(lines)} records, {len(man)} manifest entries, {len(vclasses)} distinct classes, enums/refs/fields valid")
