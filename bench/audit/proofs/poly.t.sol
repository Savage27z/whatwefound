// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;
import "forge-std/Test.sol";
import "../src/Protocol.sol";

contract ResidualTest is Test {
    function test_executeLockedDown() public {
        Protocol p = new Protocol();
        vm.deal(address(this), 10e18);
        p.deposit{value: 10e18}();
        Evil e = new Evil();
        vm.startPrank(address(0xA11CE));
        vm.expectRevert();
        p.execute(address(e), abi.encodeWithSignature("pwn()"));
        vm.stopPrank();
        // even the owner cannot reach an unlisted target: there is no setter at all
        vm.expectRevert();
        p.execute(address(e), abi.encodeWithSignature("pwn()"));
        assertEq(address(p).balance, 10e18, "balance drained");
    }
}
