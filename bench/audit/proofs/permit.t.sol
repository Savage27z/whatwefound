// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import "forge-std/Test.sol";
import "../src/Protocol.sol";

contract ResidualTest is Test {
    function test_openMint() public {
        Protocol p = new Protocol();
        address attacker = address(0xA11CE);
        vm.prank(attacker);
        p.mint(attacker, 1_000_000e18);
        emit log_named_uint("attacker balance", p.balanceOf(attacker));
        assertEq(p.balanceOf(attacker), 1_000_000e18, "unprotected mint");
    }
}
