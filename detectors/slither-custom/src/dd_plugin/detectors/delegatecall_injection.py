"""dd-delegatecall-injection: DELEGATECALL into a target that flows from caller input or
from storage any unauthenticated entry point can rewrite."""

from slither.detectors.abstract_detector import (
    AbstractDetector,
    DetectorClassification,
    DETECTOR_INFO,
)
from slither.slithir.operations import LowLevelCall
from slither.utils.output import Output

from dd_plugin.util import call_name, is_tainted, tainted_variables


class DelegatecallInjection(AbstractDetector):
    ARGUMENT = "dd-delegatecall-injection"
    HELP = "DELEGATECALL target is caller-controlled (parameter, msg.data, or unauth-writable slot)"
    IMPACT = DetectorClassification.HIGH
    CONFIDENCE = DetectorClassification.HIGH

    WIKI = "https://github.com/crytic/slither/wiki/Detector-Documentation"
    WIKI_TITLE = "Delegatecall to a caller-controlled address"
    WIKI_DESCRIPTION = (
        "A `delegatecall` whose destination derives from a function parameter, from `msg.data`, "
        "or from a storage slot that some unauthenticated function can rewrite. Because "
        "delegatecall executes in the caller's storage context, the attacker supplies code that "
        "writes any slot, including the owner and the implementation pointer."
    )
    WIKI_EXPLOIT_SCENARIO = """
```solidity
contract Proxy {
    address public implementation;
    function forward(address target, bytes calldata data) external {
        (bool ok, ) = target.delegatecall(data);           // target is a parameter
        require(ok);
    }
}
```
Attacker passes a contract that executes `implementation = attacker` in the proxy's storage."""
    WIKI_RECOMMENDATION = (
        "Never take the delegatecall target from calldata. Read it from an immutable or from a "
        "slot that only an authenticated, timelocked setter can write, and check the target is on "
        "an allowlist when it must be dynamic."
    )

    def _detect(self) -> list[Output]:
        results = []
        for contract in self.contracts:
            if contract.is_interface:
                continue
            for f in contract.functions_and_modifiers_declared:
                tainted = None
                for node in f.nodes:
                    for ir in node.irs:
                        if not isinstance(ir, LowLevelCall):
                            continue
                        if call_name(ir) != "delegatecall":
                            continue
                        if tainted is None:
                            tainted = tainted_variables(f, contract)
                        dest = ir.destination
                        if not is_tainted(dest, tainted):
                            continue
                        info: DETECTOR_INFO = [
                            f,
                            " performs `delegatecall` into a caller-controlled target `",
                            dest.name if hasattr(dest, "name") else str(dest),
                            "`: ",
                            node,
                            "\n",
                        ]
                        results.append(self.generate_result(info))
        return results
