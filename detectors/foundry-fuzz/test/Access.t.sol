// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import {Test} from "forge-std/Test.sol";
import {AccessBase, AccessRed, AccessGreen} from "../src/Access.sol";

contract AccessHandler is Test {
    AccessBase public target;
    address[3] internal actors = [address(0x10000), address(0x20000), address(0x30000)];

    constructor(AccessBase t) {
        target = t;
    }

    function setFeeRecipient(uint256 who, address r) public {
        vm.prank(actors[who % 3]);
        target.setFeeRecipient(r);
    }

    function setFeeBps(uint256 who, uint256 b) public {
        vm.prank(actors[who % 3]);
        target.setFeeBps(b);
    }

    function setPaused(uint256 who, bool p) public {
        vm.prank(actors[who % 3]);
        target.setPaused(p);
    }
}

contract AccessRedTest is Test {
    AccessRed target;
    AccessHandler handler;

    function setUp() public {
        target = new AccessRed();
        handler = new AccessHandler(target);
        targetContract(address(handler));
    }

    /// Only the deployer ever writes privileged state.
    function invariant_only_deployer_writes() public view {
        assertTrue(target.onlyDeployerWrote(), "non-deployer wrote privileged state");
    }
}

contract AccessGreenTest is Test {
    AccessGreen target;
    AccessHandler handler;

    function setUp() public {
        target = new AccessGreen();
        handler = new AccessHandler(target);
        targetContract(address(handler));
    }

    function invariant_only_deployer_writes() public view {
        assertTrue(target.onlyDeployerWrote(), "non-deployer wrote privileged state");
    }
}
