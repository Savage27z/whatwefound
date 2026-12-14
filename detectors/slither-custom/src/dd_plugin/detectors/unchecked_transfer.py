"""dd-unchecked-transfer: ERC20 transfer/transferFrom/approve return ignored, or
low-level call/send success flag ignored."""

from slither.detectors.abstract_detector import (
    AbstractDetector,
    DetectorClassification,
    DETECTOR_INFO,
)
from slither.slithir.operations import HighLevelCall, LowLevelCall, Send
from slither.utils.output import Output

from dd_plugin.util import call_name, discarded_lvalues

TOKEN_CALLS = ("transfer", "transferFrom", "approve")
LOW_LEVEL = ("call", "send", "staticcall")


class UncheckedTransfer(AbstractDetector):
    ARGUMENT = "dd-unchecked-transfer"
    HELP = "Return value of an external call whose failure is meaningful is discarded"
    IMPACT = DetectorClassification.HIGH
    CONFIDENCE = DetectorClassification.HIGH

    WIKI = "https://github.com/crytic/slither/wiki/Detector-Documentation"
    WIKI_TITLE = "Unchecked external call return value"
    WIKI_DESCRIPTION = (
        "A call to an ERC20 `transfer`/`transferFrom`/`approve` (which return `false` rather than "
        "reverting in several widely used tokens) or to a low-level `call`/`send` whose success "
        "flag drives the outcome has its result discarded: no later instruction reads the value, "
        "so a failed transfer looks identical to a successful one."
    )
    WIKI_EXPLOIT_SCENARIO = """
```solidity
function withdraw(uint256 amount) external {
    require(balances[msg.sender] >= amount);
    balances[msg.sender] -= amount;      // effect booked
    token.transfer(msg.sender, amount);  // result discarded
}
```
For a token that returns `false` instead of reverting, the caller's balance is debited and no
tokens move; repeating drains the vault."""
    WIKI_RECOMMENDATION = (
        "Use `SafeERC20.safeTransfer`/`safeTransferFrom`, or assert the boolean: "
        "`require(token.transfer(to, amt), \"transfer failed\")`; for low-level calls require the "
        "success flag and bubble up the revert data."
    )

    def _detect(self) -> list[Output]:
        results = []
        for contract in self.contracts:
            if contract.is_interface:
                continue
            for f in contract.functions_and_modifiers_declared:
                for node, ir in sorted(discarded_lvalues(f), key=lambda t: t[0].node_id):
                    if isinstance(ir, HighLevelCall):
                        name = call_name(ir)
                        if name not in TOKEN_CALLS:
                            continue
                        what = f"ERC20 `{name}` return value"
                    elif isinstance(ir, (LowLevelCall, Send)):
                        name = call_name(ir) or "call"
                        if not isinstance(ir, Send) and name not in LOW_LEVEL:
                            continue
                        what = f"low-level `{name}` success flag"
                    else:
                        continue
                    info: DETECTOR_INFO = [
                        f,
                        " discards the ",
                        what,
                        " of this call: ",
                        node,
                        "\n",
                    ]
                    results.append(self.generate_result(info))
        return results
