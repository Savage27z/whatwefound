"""dd-unprotected-initializer: public initializer with no initializer guard and no caller check."""

import re

from slither.detectors.abstract_detector import (
    AbstractDetector,
    DetectorClassification,
    DETECTOR_INFO,
)
from slither.utils.output import Output

from dd_plugin.util import entry_functions, is_guarded, state_writes

INIT_NAME_RE = re.compile(r"^_*(init|initialize)\w*$", re.I)
INIT_GUARD_MOD_RE = re.compile(r"(initializer|reinitializer|onlyinitializing|onlyproxy)", re.I)
INIT_FLAG_RE = re.compile(r"(initial|inited|setup|version)", re.I)


def _has_init_guard(f) -> bool:
    if any(INIT_GUARD_MOD_RE.search(m.name) for m in f.modifiers):
        return True
    for node in f.nodes:
        if node.contains_if() or node.contains_require_or_assert():
            if any(INIT_FLAG_RE.search(v.name) for v in node.variables_read):
                return True
    return False


class UnprotectedInitializer(AbstractDetector):
    ARGUMENT = "dd-unprotected-initializer"
    HELP = "Public initializer writes privileged state with no initializer guard"
    IMPACT = DetectorClassification.HIGH
    CONFIDENCE = DetectorClassification.MEDIUM

    WIKI = "https://github.com/crytic/slither/wiki/Detector-Documentation"
    WIKI_TITLE = "Unprotected initializer"
    WIKI_DESCRIPTION = (
        "A function named like an initializer is externally callable, writes privileged storage, "
        "and is neither guarded by an `initializer`-style modifier nor by a re-initialization "
        "flag, nor by a caller check. For a proxy that was deployed with an empty constructor, the "
        "first account to call it becomes the owner."
    )
    WIKI_EXPLOIT_SCENARIO = """
```solidity
contract Impl {
    address public owner;
    function initialize(address o) external { owner = o; }
}
```
Anyone calls `initialize(attacker)` on the freshly deployed implementation or proxy and owns it."""
    WIKI_RECOMMENDATION = (
        "Use OpenZeppelin `initializer`/`reinitializer` with `_disableInitializers()` in the "
        "implementation constructor, or make the initializer `onlyOwner`/atomic inside the "
        "deployment transaction."
    )

    def _detect(self) -> list[Output]:
        results = []
        for contract in self.contracts:
            if contract.is_interface or contract.is_library:
                continue
            for f in entry_functions(contract):
                if not INIT_NAME_RE.match(f.name):
                    continue
                if not state_writes(f):
                    continue
                if _has_init_guard(f) or is_guarded(f):
                    continue
                info: DETECTOR_INFO = [
                    f,
                    " is an unguarded initializer: no `initializer` modifier, no re-init flag and "
                    "no caller check before its privileged writes.\n",
                ]
                results.append(self.generate_result(info))
        return results
