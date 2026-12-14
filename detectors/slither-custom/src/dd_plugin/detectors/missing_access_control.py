"""dd-missing-access-control: unguarded entry point writing a sensitive storage slot."""

from slither.detectors.abstract_detector import (
    AbstractDetector,
    DetectorClassification,
    DETECTOR_INFO,
)
from slither.utils.output import Output

from dd_plugin.util import SENSITIVE_STATE_RE, entry_functions, is_guarded, state_writes


class MissingAccessControl(AbstractDetector):
    ARGUMENT = "dd-missing-access-control"
    HELP = "State-changing external function writes a privileged slot with no caller check"
    IMPACT = DetectorClassification.HIGH
    CONFIDENCE = DetectorClassification.MEDIUM

    WIKI = "https://github.com/crytic/slither/wiki/Detector-Documentation"
    WIKI_TITLE = "Missing access control on a privileged state write"
    WIKI_DESCRIPTION = (
        "A public or external state-changing function writes a storage variable that controls "
        "privilege or economics (owner, fee, oracle, implementation, ...) without any caller "
        "check: no authentication modifier and no `msg.sender`/owner condition on the path to "
        "the write."
    )
    WIKI_EXPLOIT_SCENARIO = """
```solidity
contract Vault {
    address public feeRecipient;
    function setFeeRecipient(address r) external { feeRecipient = r; }  // anyone
}
```
Any account calls `setFeeRecipient` and redirects protocol fees."""
    WIKI_RECOMMENDATION = (
        "Add `onlyOwner`/role modifier or an explicit `require(msg.sender == owner)` before the "
        "write, and cover it with a test asserting a non-privileged caller reverts."
    )

    def _detect(self) -> list[Output]:
        results = []
        for contract in self.contracts:
            if contract.is_interface or contract.is_library:
                continue
            for f in entry_functions(contract):
                seen = set()
                for node, sv in state_writes(f):
                    if sv.name in seen or not SENSITIVE_STATE_RE.search(sv.name):
                        continue
                    if is_guarded(f, node):
                        continue
                    seen.add(sv.name)
                    info: DETECTOR_INFO = [
                        f,
                        " is externally callable and writes privileged slot `",
                        sv.name,
                        "` with no caller authentication: ",
                        node,
                        "\n",
                    ]
                    results.append(self.generate_result(info))
        return results
