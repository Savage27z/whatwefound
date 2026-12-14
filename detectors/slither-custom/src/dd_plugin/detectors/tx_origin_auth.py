"""dd-tx-origin-auth: tx.origin used as an authorization condition that guards state change."""

from slither.detectors.abstract_detector import (
    AbstractDetector,
    DetectorClassification,
    DETECTOR_INFO,
)
from slither.utils.output import Output

from dd_plugin.util import is_external_call, state_writes


class TxOriginAuth(AbstractDetector):
    ARGUMENT = "dd-tx-origin-auth"
    HELP = "tx.origin used for authorization in a condition that guards a state or value change"
    IMPACT = DetectorClassification.HIGH
    CONFIDENCE = DetectorClassification.MEDIUM

    WIKI = "https://github.com/crytic/slither/wiki/Detector-Documentation"
    WIKI_TITLE = "tx.origin as an authorization primitive"
    WIKI_DESCRIPTION = (
        "A condition compares `tx.origin` against an authorized account and the condition gates a "
        "storage write or an external call. `tx.origin` is the transaction's original sender, so "
        "any contract the victim calls can act on the victim's authority by calling in."
    )
    WIKI_EXPLOIT_SCENARIO = """
```solidity
contract Wallet {
    address public owner;
    function send(address to, uint256 amt) external {
        require(tx.origin == owner);   // the phished user's EOA
        payable(to).transfer(amt);
    }
}
```
The victim signs a transaction to an attacker contract at the same origin; the attacker contract
calls `send(attacker, balance)` and passes the `tx.origin` check."""
    WIKI_RECOMMENDATION = (
        "Authorize on `msg.sender` (or a role check) and, where a meta-transaction needs it, "
        "verify a signature over the *intended* call instead of trusting `tx.origin`."
    )

    def _detect(self) -> list[Output]:
        results = []
        for contract in self.contracts:
            if contract.is_interface:
                continue
            for f in contract.functions_and_modifiers_declared:
                for node in f.nodes:
                    if not (node.contains_if() or node.contains_require_or_assert()):
                        continue
                    if not any(s.name == "tx.origin" for s in node.solidity_variables_read):
                        continue
                    if any(s.name == "msg.sender" for s in node.solidity_variables_read):
                        continue
                    gates_change = bool(state_writes(f)) or any(
                        is_external_call(ir) for n in f.nodes for ir in n.irs
                    )
                    if not gates_change:
                        continue
                    info: DETECTOR_INFO = [
                        f,
                        " authorizes with `tx.origin` and that check gates a state or value "
                        "change: ",
                        node,
                        "\n",
                    ]
                    results.append(self.generate_result(info))
                    break
        return results
