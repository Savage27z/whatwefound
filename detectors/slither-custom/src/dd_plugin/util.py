"""Shared IR helpers for the dd detector pack.

Everything here is intentionally conservative: each helper answers a narrow
question over SlithIR so the detectors stay high precision.
"""

import re

from slither.core.declarations import Contract, Function, FunctionContract, SolidityFunction
from slither.core.declarations.solidity_variables import SolidityVariable
from slither.core.variables.state_variable import StateVariable
from slither.slithir.operations import (
    HighLevelCall,
    LowLevelCall,
    Send,
    Transfer,
    Operation,
)
from slither.slithir.variables import Constant

AUTH_MODIFIER_RE = re.compile(
    r"(only|auth|admin|owner|role|guard|restricted|gated|permissioned|requiresauth|multisig|timelock)",
    re.I,
)
GUARD_MODIFIER_RE = re.compile(r"(nonreentrant|lock|mutex|reentrancyguard|noreentrancy)", re.I)
AUTH_IDENT_RE = re.compile(
    r"^(owner|admin|governance|governor|guardian|keeper|operator|authority|roles|hasRole|isOwner|pauser|timelock)",
    re.I,
)
SENSITIVE_STATE_RE = re.compile(
    r"(owner|admin|fee|oracle|impl|router|minter|paus|treasury|manager|guardian|whitelist|"
    r"allow|price|rate|threshold|signer|beneficiary|operator|keeper|delegate|hook|wallet|"
    r"collateral|cap|liquidity|reserve|implementation|target)",
    re.I,
)
SLIPPAGE_PARAM_RE = re.compile(r"(min|slippage|limit|maxin|maxamount|amountoutmin|amountinmax)", re.I)
SWAP_CALL_RE = re.compile(r"^(swap|exactinput|exactoutput|exchange|addliquidity|removeliquidity)", re.I)
TRANSFER_CALLS = ("transfer", "transferFrom", "approve", "send", "push")


def entry_functions(contract: Contract) -> list[FunctionContract]:
    """Public/external, implemented, not constructor/receive/fallback, state changing."""
    out = []
    for f in contract.functions:
        if f.is_constructor or f.is_constructor_variables:
            continue
        if f.is_fallback or f.is_receive:
            continue
        if f.visibility not in ("public", "external"):
            continue
        if f.view or f.pure:
            continue
        if not f.is_implemented:
            continue
        out.append(f)
    return out


def has_auth_modifier(f: Function) -> bool:
    return any(AUTH_MODIFIER_RE.search(m.name) for m in f.modifiers)


def has_reentrancy_guard(f: Function) -> bool:
    return any(GUARD_MODIFIER_RE.search(m.name) for m in f.modifiers)


def condition_reads_caller(node) -> bool:
    for svar in node.solidity_variables_read:
        if svar.name in ("msg.sender", "tx.origin", "msg.data", "msg.sig"):
            return True
    for var in node.variables_read:
        if isinstance(var, StateVariable) and AUTH_IDENT_RE.search(var.name):
            return True
    return False


def node_index_map(f: Function) -> dict:
    return {n: i for i, n in enumerate(f.nodes)}


def has_inline_auth_before(f: Function, write_node) -> bool:
    """True if some conditional before `write_node` inspects the caller or an auth state var."""
    for node in f.nodes:
        if node is write_node:
            return False
        if (node.contains_if() or node.contains_require_or_assert()) and condition_reads_caller(node):
            return True
    return False


def is_guarded(f: Function, write_node=None) -> bool:
    if has_auth_modifier(f):
        return True
    if write_node is not None:
        return has_inline_auth_before(f, write_node)
    return any(
        (n.contains_if() or n.contains_require_or_assert()) and condition_reads_caller(n)
        for n in f.nodes
    )


def written_state(lv):
    """Resolve an IR lvalue to the StateVariable it writes, through references."""
    seen = 0
    while lv is not None and seen < 8:
        if isinstance(lv, StateVariable):
            return lv
        lv = getattr(lv, "points_to", None)
        seen += 1
    return None


def state_writes(f: Function) -> list[tuple[object, StateVariable]]:
    """(node, state variable) pairs for direct storage writes."""
    out = []
    for node in f.nodes:
        for ir in node.irs:
            sv = written_state(getattr(ir, "lvalue", None))
            if sv is not None:
                out.append((node, sv))
    return out


def call_name(ir) -> str:
    n = getattr(ir, "function_name", None)
    if n is None:
        return ""
    v = getattr(n, "value", n)
    return v if isinstance(v, str) else str(v)


def is_external_call(ir) -> bool:
    if isinstance(ir, (Send, Transfer)):
        return True
    if isinstance(ir, (HighLevelCall, LowLevelCall)):
        dest = getattr(ir, "destination", None)
        if isinstance(dest, SolidityFunction):
            return False
        return True
    return False


def calls_to(ir, names) -> bool:
    return isinstance(ir, HighLevelCall) and call_name(ir) in names


def _defs(f: Function) -> dict:
    out = {}
    for node in f.nodes:
        for ir in node.irs:
            lv = getattr(ir, "lvalue", None)
            if lv is not None:
                out[lv] = ir
    return out


def resolve_constant(f: Function, var, defs=None, depth=0):
    """Follow assignments/type conversions back to an integer constant, if there is one."""
    if isinstance(var, Constant):
        return var
    if depth > 6:
        return None
    defs = defs if defs is not None else _defs(f)
    ir = defs.get(var)
    if ir is None:
        return None
    val = getattr(ir, "rvalue", None)
    if val is None:
        val = getattr(ir, "variable", None)
    if val is None or val is var:
        return None
    return resolve_constant(f, val, defs, depth + 1)


def literal_zero(var) -> bool:
    return isinstance(var, Constant) and getattr(var, "value", None) == 0


def literal_max_int(var) -> bool:
    if not isinstance(var, Constant):
        return False
    v = getattr(var, "value", None)
    try:
        return isinstance(v, int) and v >= 2**200
    except TypeError:
        return False


def _root_of(var, seen=None):
    """Follow LocalVariable aliases (points_to / local var indirection) one level."""
    seen = seen or set()
    if var in seen:
        return var
    seen.add(var)
    nxt = getattr(var, "points_to", None)
    if nxt is not None and nxt is not var:
        return _root_of(nxt, seen)
    return var


def tainted_variables(f: Function, contract: Contract) -> set:
    """IR variables in `f` whose value derives from caller input or from a
    storage slot an unauthenticated function can rewrite."""
    tainted = set()
    tainted.update(f.parameters)
    for sv in ("msg.sender", "msg.data"):
        try:
            tainted.add(SolidityVariable(sv))
        except AssertionError:
            pass

    # storage an unauthenticated entry point can rewrite
    for other in entry_functions(contract):
        if has_auth_modifier(other):
            continue
        for node in other.nodes:
            if not is_guarded(other, node):
                for _, sv in state_writes(other):
                    tainted.add(sv)

    for _ in range(4):
        before = len(tainted)
        for node in f.nodes:
            for ir in node.irs:
                lv = getattr(ir, "lvalue", None)
                if lv is None:
                    continue
                reads = list(getattr(ir, "read", []) or [])
                # arguments are already part of `read` for calls, but be explicit
                reads += list(getattr(ir, "arguments", []) or [])
                if any(_root_of(r) in tainted for r in reads):
                    tainted.add(_root_of(lv))
                    tainted.add(lv)
        if len(tainted) == before:
            break
    return tainted


def is_tainted(var, tainted: set) -> bool:
    return var in tainted or _root_of(var) in tainted


def discarded_lvalues(f: Function) -> set:
    """LValues that no operation in the function ever reads (result thrown away)."""
    used = set()
    for node in f.nodes:
        for ir in node.irs:
            for r in getattr(ir, "read", []) or []:
                used.add(r)
            for r in getattr(ir, "arguments", []) or []:
                used.add(r)
    out = set()
    for node in f.nodes:
        for ir in node.irs:
            lv = getattr(ir, "lvalue", None)
            if lv is not None and lv not in used:
                out.add((node, ir))
    return out


def function_reads_state(f: Function) -> bool:
    return any(
        isinstance(v, StateVariable) for n in f.nodes for v in n.variables_read
    )


def called_function_names(f: Function) -> set:
    names = set()
    for node in f.nodes:
        for ir in node.irs:
            if isinstance(ir, (HighLevelCall, LowLevelCall)):
                fn = ir.function_name
                if isinstance(fn, str):
                    names.add(fn)
    return names


def all_state_names(contract: Contract) -> set:
    return {v.name for v in contract.state_variables}
