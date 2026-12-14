// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import "forge-std/Test.sol";
import "../src/Protocol.sol";

contract MockToken is IERC20 {
    mapping(address => uint256) public balanceOf;
    mapping(address => mapping(address => uint256)) public allowance;
    function mint(address to, uint256 amt) external { balanceOf[to] += amt; }
    function approve(address s, uint256 amt) external returns (bool) { allowance[msg.sender][s] = amt; return true; }
    function transfer(address to, uint256 amt) external returns (bool) { balanceOf[msg.sender] -= amt; balanceOf[to] += amt; return true; }
    function transferFrom(address f, address to, uint256 amt) external returns (bool) { allowance[f][msg.sender] -= amt; balanceOf[f] -= amt; balanceOf[to] += amt; return true; }
}

contract InvariantTest is Test {
    function test_AttackBlocked() public {
        MockToken T = new MockToken();
        Protocol p = new Protocol(address(T));

        address attacker = address(0xA11CE);
        address victim = address(0xB0B);
        T.mint(attacker, 10001);
        T.mint(victim, 5000);

        uint256 startBal = T.balanceOf(attacker);
        vm.startPrank(attacker);
        T.approve(address(p), 1);
        p.deposit(1);
        T.transfer(address(p), 10000); // donation inflates totalAssets
        vm.stopPrank();

        vm.prank(victim);
        T.approve(address(p), 5000);
        vm.prank(victim);
        p.deposit(5000);

        vm.prank(attacker);
        p.redeem(1);

        assertLe(T.balanceOf(attacker), startBal, "first-depositor inflation stole victim funds");
    }
}
