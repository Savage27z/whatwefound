// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;
import "forge-std/Test.sol";
import "../src/Protocol.sol";

contract MockToken is IERC20 {
    mapping(address => uint256) public balanceOf;
    function mint(address to, uint256 amt) external { balanceOf[to] += amt; }
    function transfer(address to, uint256 amt) external returns (bool) { balanceOf[msg.sender] -= amt; balanceOf[to] += amt; return true; }
}

contract ResidualTest is Test {
    function test_zeroSignerRejected() public {
        MockToken T = new MockToken();
        Protocol p = new Protocol(address(this), address(T));
        T.mint(address(p), 1000);
        address attacker = address(0xA77);
        vm.prank(attacker);
        vm.expectRevert();
        p.claim(0, bytes32(0), bytes32(0));   // ecrecover -> address(0)
        assertEq(T.balanceOf(attacker), 0, "zero-signer bypass paid out");
    }
}
