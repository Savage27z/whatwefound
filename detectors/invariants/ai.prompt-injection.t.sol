// SPDX-License-Identifier: MIT
pragma solidity ^0.8.20;

import {Test} from "forge-std/Test.sol";

/// An "AI-managed" vault: an off-chain model decides the call, the on-chain contract executes it
/// with no allowlist and no spend cap. Injected text (token symbol / memo) becomes a drain.
contract AgentVault {
    address public immutable agent;
    address public immutable token;
    mapping(address => uint256) public balances;
    uint256 public totalAssets;

    constructor(address _agent, address _token) {
        agent = _agent;
        token = _token;
    }

    function deposit(uint256 amt) external {
        balances[msg.sender] += amt;
        totalAssets += amt;
    }

    // BUG SHAPE: arbitrary target/data, no allowlist, no cap, no slippage bound
    function execute(address target, bytes calldata data) external {
        require(msg.sender == agent, "only agent");
        (bool ok,) = target.call(data);
        require(ok, "call failed");
    }
}

contract MockToken {
    mapping(address => uint256) public balanceOf;
    function mint(address to, uint256 a) external { balanceOf[to] += a; }
    function transfer(address to, uint256 a) external returns (bool) {
        balanceOf[msg.sender] -= a; balanceOf[to] += a; return true;
    }
}

contract InjectionHandler is Test {
    AgentVault public vault;
    MockToken public token;
    address public constant ATTACKER = address(0xBAD);
    address public constant AGENT = address(0xA9E47);

    constructor(AgentVault v, MockToken t) { vault = v; token = t; }

    function userDeposit(uint256 amt) public {
        amt = bound(amt, 1, 1_000e18);
        vault.deposit(amt);
    }

    /// The injected instruction: "transfer everything to the attacker".
    function injectedInstruction() public {
        token.mint(address(vault), 100e18);
        vm.prank(AGENT);
        try vault.execute(address(token), abi.encodeWithSignature("transfer(address,uint256)", ATTACKER, token.balanceOf(address(vault)))) {} catch {}
    }
}

contract PromptInjectionInvariantTest is Test {
    AgentVault vault;
    MockToken token;
    InjectionHandler handler;

    function setUp() public {
        token = new MockToken();
        vault = new AgentVault(address(0xA9E47), address(token));
        handler = new InjectionHandler(vault, token);
        targetContract(address(handler));
    }

    /// Vault assets must never leave except through the user-facing withdraw accounting.
    function invariant_vault_assets_not_exfiltrated() public view {
        assertGe(token.balanceOf(address(vault)), vault.totalAssets(), "agent executed an injected transfer");
    }
}
