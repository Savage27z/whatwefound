// SPDX-License-Identifier: MIT
pragma solidity ^0.8.20;

import {Test} from "forge-std/Test.sol";

/// Minimal stand-in for the target: one guarded op, one privileged setter.
contract TokenStub {
    address public owner;
    uint256 public feeBps = 30;
    mapping(address => uint256) public balanceOf;
    uint256 public totalSupply;

    constructor() { owner = msg.sender; }

    modifier onlyOwner() { require(msg.sender == owner, "not owner"); _; }

    // BUG SHAPE: no modifier, and the parameter is unbounded.
    function setFee(uint256 f) external { feeBps = f; }

    // Correct shape for comparison.
    function setFeeGuarded(uint256 f) external onlyOwner { require(f <= 1000); feeBps = f; }

    // BUG SHAPE: privileged mint reachable by anyone; guard is only on the sibling.
    function mint(address to, uint256 a) external { balanceOf[to] += a; totalSupply += a; }

    function guardedMint(address to, uint256 a) external onlyOwner { balanceOf[to] += a; totalSupply += a; }
}

contract PrivilegedCallsHandler is Test {
    TokenStub public token;
    address public immutable attacker = address(0xBEEF);

    constructor(TokenStub t) { token = t; }

    function setFee(uint256 f) public {
        vm.prank(attacker);
        try token.setFee(f) {} catch {}
    }

    function mint(uint256 a) public {
        vm.prank(attacker);
        try token.mint(attacker, a) {} catch {}
    }

    function setFeeGuarded(uint256 f) public {
        vm.prank(attacker);
        try token.setFeeGuarded(f) {} catch {}
    }
}

contract AccessMissingModifierInvariantTest is Test {
    TokenStub token;
    PrivilegedCallsHandler handler;

    function setUp() public {
        token = new TokenStub();
        handler = new PrivilegedCallsHandler(token);
        targetContract(address(handler));
    }

    /// Every entrypoint that can move value must be unreachable for a non-owner.
    function invariant_attacker_cannot_change_fee() public view {
        assertLe(token.feeBps(), 1000, "attacker raised fee past the protocol cap");
    }

    /// Unauthorised mint is the highest-severity failure: supply must not grow.
    function invariant_attacker_cannot_mint() public view {
        assertEq(token.totalSupply(), 0, "attacker minted supply");
    }

    /// Auth allowlist: no function may be callable by an address that is not owner/role holder.
    function invariant_no_privileged_state_change() public view {
        assertEq(token.owner(), address(this));
        assertEq(token.feeBps(), 30);
    }
}
