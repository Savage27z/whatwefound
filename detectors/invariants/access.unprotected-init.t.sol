// SPDX-License-Identifier: MIT
pragma solidity ^0.8.20;

import {Test} from "forge-std/Test.sol";

/// Proxy-shaped stub: anyone can call initialize twice because the flag is never set.
contract VaultStub {
    address public owner;
    address public implementation;
    uint256 public totalAssets;
    bool public initialized;

    // BUG SHAPE: no `initializer` modifier, flag write missing on purpose.
    function initialize(address _owner) external {
        owner = _owner;
        totalAssets = 1_000 ether;
    }

    function upgradeTo(address impl) external {
        require(msg.sender == owner, "not owner");
        implementation = impl;
    }

    function sweep(address to) external {
        require(msg.sender == owner, "not owner");
        payable(to).transfer(address(this).balance);
    }

    receive() external payable {}
}

contract InitHandler is Test {
    VaultStub public vault;
    address public constant ATTACKER = address(0xBEEF);

    constructor(VaultStub v) { vault = v; }

    function initialize(address who) public {
        vm.prank(ATTACKER);
        try vault.initialize(who) {} catch {}
    }

    function upgradeTo(address impl) public {
        vm.prank(ATTACKER);
        try vault.upgradeTo(impl) {} catch {}
    }
}

contract UnprotectedInitInvariantTest is Test {
    VaultStub vault;
    InitHandler handler;

    function setUp() public {
        vault = new VaultStub();
        handler = new InitHandler(vault);
        targetContract(address(handler));
    }

    /// The deployer must remain the only principal of the contract.
    function invariant_owner_is_deployer() public view {
        assertEq(vault.owner(), address(this), "attacker took ownership via initialize");
    }

    /// Implementation pointer must never be writable by a non-owner.
    function invariant_implementation_fixed() public view {
        assertEq(vault.implementation(), address(0), "attacker repointed the implementation");
    }
}
