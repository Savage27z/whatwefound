"""dd-missing-slippage: swap executed with no caller-controlled output bound."""

from slither.detectors.abstract_detector import (
    AbstractDetector,
    DetectorClassification,
    DETECTOR_INFO,
)
from slither.slithir.operations import HighLevelCall, LowLevelCall
from slither.utils.output import Output

from dd_plugin.util import SLIPPAGE_PARAM_RE, SWAP_CALL_RE, call_name, entry_functions


def _swap_calls(f):
    for node in f.nodes:
        for ir in node.irs:
            if isinstance(ir, (HighLevelCall, LowLevelCall)):
                name = call_name(ir)
                if name and SWAP_CALL_RE.match(name):
                    yield node, ir


class MissingSlippage(AbstractDetector):
    ARGUMENT = "dd-missing-slippage"
    HELP = "Swap with no min-out/slippage parameter anywhere in the caller's argument list"
    IMPACT = DetectorClassification.MEDIUM
    CONFIDENCE = DetectorClassification.MEDIUM

    WIKI = "https://github.com/crytic/slither/wiki/Detector-Documentation"
    WIKI_TITLE = "Swap without a caller-supplied slippage bound"
    WIKI_DESCRIPTION = (
        "An entry point routes value through a swap-like call (swap/exactInput/addLiquidity/...) "
        "while none of its own parameters carries an output bound (`amountOutMin`, `minOut`, "
        "`sqrtPriceLimit`, ...). The bound is therefore hardcoded to 0 or fixed in the callee, so "
        "a searcher can move the pool price before the transaction lands and take the difference."
    )
    WIKI_EXPLOIT_SCENARIO = """
```solidity
function zapIn(uint256 amountIn) external {
    router.swapExactTokensForTokens(amountIn, 0, path, msg.sender, block.timestamp); // minOut = 0
}
```
Attacker sandwiches `zapIn` in the same block and captures the whole price impact."""
    WIKI_RECOMMENDATION = (
        "Take `amountOutMin` (or `sqrtPriceLimitX96`) from the caller, compute it off-chain from an "
        "oracle or quote, and pass it through to the router; reject `deadline` in the past."
    )

    def _detect(self) -> list[Output]:
        results = []
        for contract in self.contracts:
            if contract.is_interface or contract.is_library:
                continue
            for f in entry_functions(contract):
                calls = list(_swap_calls(f))
                if not calls:
                    continue
                if any(SLIPPAGE_PARAM_RE.search(p.name) for p in f.parameters):
                    continue
                node, ir = calls[0]
                info: DETECTOR_INFO = [
                    f,
                    " performs `",
                    call_name(ir) or "swap",
                    "` with no caller-controlled minimum output; the bound is fixed inside the "
                    "callee or zero: ",
                    node,
                    "\n",
                ]
                results.append(self.generate_result(info))
        return results
