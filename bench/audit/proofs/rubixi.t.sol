// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;
import "forge-std/Test.sol";
import "../src/Protocol.sol";

contract ResidualTest is Test {
    function test_withdrawAllIsOwnerOnly() public {
        Protocol p = new Protocol();
        vm.deal(address(this), 10e18);
        p.deposit{value: 10e18}();
        vm.prank(address(0xA11CE));
        vm.expectRevert();
        p.withdrawAll();
        assertEq(address(p).balance, 10e18, "non-owner drained the contract");
    }
}
