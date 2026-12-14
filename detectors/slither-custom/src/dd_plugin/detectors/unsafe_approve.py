"""dd-unsafe-approve: unbounded approval that is either reset-less or granted to a
caller-controlled spender."""

from slither.detectors.abstract_detector import (
    AbstractDetector,
    DetectorClassification,
    DETECTOR_INFO,
)
from slither.slithir.operations import HighLevelCall
from slither.utils.output import Output

from dd_plugin.util import (
    call_name,
    is_tainted,
    literal_max_int,
    literal_zero,
    resolve_constant,
    tainted_variables,
)


class UnsafeApprove(AbstractDetector):
    ARGUMENT = "dd-unsafe-approve"
    HELP = "approve(type(uint).max) never reset, or granted to a caller-controlled spender"
    IMPACT = DetectorClassification.MEDIUM
    CONFIDENCE = DetectorClassification.MEDIUM

    WIKI = "https://github.com/crytic/slither/wiki/Detector-Documentation"
    WIKI_TITLE = "Unsafe approve pattern"
    WIKI_DESCRIPTION = (
        "An unlimited allowance is granted and never cleared, or an unlimited allowance is granted "
        "to a spender the caller controls. Two consequences: a caller-supplied spender keeps an "
        "unbounded claim on the contract's tokens, and tokens that require a zero-first reset "
        "(USDT) revert, so the code path silently breaks."
    )
    WIKI_EXPLOIT_SCENARIO = """
```solidity
function approveFor(address spender) external {
    token.approve(spender, type(uint256).max);   // caller picks the spender
}
```
Any account calls `approveFor(attacker)` and then pulls the protocol's entire token balance."""
    WIKI_RECOMMENDATION = (
        "Approve exact amounts (`SafeERC20.forceApprove`), clear the allowance when the operation "
        "ends, and never let the spender be a parameter of an unauthenticated function."
    )

    def _detect(self) -> list[Output]:
        results = []
        for contract in self.contracts:
            if contract.is_interface:
                continue
            for f in contract.functions_and_modifiers_declared:
                approves = []
                resets_spender = set()
                tainted = None
                for node in f.nodes:
                    for ir in node.irs:
                        if not isinstance(ir, HighLevelCall) or call_name(ir) != "approve":
                            continue
                        args = list(ir.arguments)
                        if len(args) != 2:
                            continue
                        spender, amount = args[0], args[1]
                        amount = resolve_constant(f, amount) or amount
                        if literal_zero(amount):
                            resets_spender.add(spender)
                            continue
                        approves.append((node, spender, amount))
                for node, spender, amount in approves:
                    if not literal_max_int(amount):
                        continue
                    if tainted is None:
                        tainted = tainted_variables(f, contract)
                    caller_spender = is_tainted(spender, tainted)
                    reset = any(spender == s for s in resets_spender)
                    if reset and not caller_spender:
                        continue
                    why = (
                        "an unlimited allowance is granted to a spender the caller controls"
                        if caller_spender
                        else "an unlimited allowance is granted and never reset"
                    )
                    info: DETECTOR_INFO = [f, f": {why}: ", node, "\n"]
                    results.append(self.generate_result(info))
        return results
