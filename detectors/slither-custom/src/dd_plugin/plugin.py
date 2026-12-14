"""Entry point for `slither_analyzer.plugin`; see pyproject.toml."""

from dd_plugin.detectors.missing_access_control import MissingAccessControl
from dd_plugin.detectors.unchecked_transfer import UncheckedTransfer
from dd_plugin.detectors.delegatecall_injection import DelegatecallInjection
from dd_plugin.detectors.tx_origin_auth import TxOriginAuth
from dd_plugin.detectors.unprotected_initializer import UnprotectedInitializer
from dd_plugin.detectors.missing_slippage import MissingSlippage
from dd_plugin.detectors.unsafe_approve import UnsafeApprove
from dd_plugin.detectors.reentrancy_no_cei import ReentrancyNoCEI

DETECTORS = [
    MissingAccessControl,
    UncheckedTransfer,
    DelegatecallInjection,
    TxOriginAuth,
    UnprotectedInitializer,
    MissingSlippage,
    UnsafeApprove,
    ReentrancyNoCEI,
]


def make_plugin():
    return DETECTORS, []
