// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;
import "forge-std/Test.sol";
import "../src/Protocol.sol";

contract ResidualTest is Test {
    function test_cannotReinitOrDrain() public {
        Protocol p = new Protocol();
        vm.deal(address(this), 10e18);
        (bool s, ) = address(p).call{value: 10e18}("");
        assertTrue(s);
        vm.startPrank(address(0xA11CE));
        vm.expectRevert();
        p.initWallet(address(0xA11CE));
        vm.expectRevert();
        p.emergencyDrain();
        vm.stopPrank();
        assertEq(address(p).balance, 10e18, "attacker took the balance");
        assertEq(p.owner(), address(this));
    }
}
