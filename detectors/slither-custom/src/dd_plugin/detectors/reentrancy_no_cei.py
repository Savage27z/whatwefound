"""dd-reentrancy-no-cei: storage written after an external call, without a reentrancy guard."""

from slither.detectors.abstract_detector import (
    AbstractDetector,
    DetectorClassification,
    DETECTOR_INFO,
)
from slither.utils.output import Output

from dd_plugin.util import entry_functions, has_reentrancy_guard, is_external_call, written_state


class ReentrancyNoCEI(AbstractDetector):
    ARGUMENT = "dd-reentrancy-no-cei"
    HELP = "External call happens before the storage update that refunds/credits the caller"
    IMPACT = DetectorClassification.HIGH
    CONFIDENCE = DetectorClassification.MEDIUM

    WIKI = "https://github.com/crytic/slither/wiki/Detector-Documentation"
    WIKI_TITLE = "Reentrancy: state written after an external call"
    WIKI_DESCRIPTION = (
        "In an entry point the IR order is an external call (native transfer, token transfer, or a "
        "call into another contract) followed by a write to storage that the same function used to "
        "authorize that call, and the function holds no reentrancy guard. The callee can re-enter "
        "before the debit is recorded, repeating the payment against an unchanged balance."
    )
    WIKI_EXPLOIT_SCENARIO = """
```solidity
function withdraw() external {
    uint256 bal = balances[msg.sender];
    require(bal > 0);
    payable(msg.sender).transfer(bal);      // external call first
    balances[msg.sender] = 0;               // effect after: re-entered on the stale balance
}
```
The attacker's fallback calls `withdraw` again before the balance is zeroed."""
    WIKI_RECOMMENDATION = (
        "Apply checks-effects-interactions: zero the balance (or pull the payment) before any "
        "external call, and add a `nonReentrant` guard as defence in depth."
    )

    def _detect(self) -> list[Output]:
        results = []
        for contract in self.contracts:
            if contract.is_interface:
                continue
            for f in entry_functions(contract):
                if has_reentrancy_guard(f):
                    continue
                call_seen = False
                reported = False
                for node in f.nodes:
                    if reported:
                        break
                    for ir in node.irs:
                        if is_external_call(ir):
                            call_seen = True
                            continue
                        if not call_seen:
                            continue
                        sv = written_state(getattr(ir, "lvalue", None))
                        if sv is None:
                            continue
                        info: DETECTOR_INFO = [
                            f,
                            " writes `",
                            sv.name,
                            "` after an external call and has no reentrancy guard: ",
                            node,
                            "\n",
                        ]
                        results.append(self.generate_result(info))
                        reported = True
                        break
        return results
