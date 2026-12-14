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
        MockToken A = new MockToken();
        MockToken B = new MockToken();
        Protocol p = new Protocol(address(A), address(B), 1000, 1000);
        A.mint(address(p), 1000);
        B.mint(address(p), 1000);

        address attacker = address(0xA77);
        address victim = address(0x71C);
        A.mint(attacker, 300);
        A.mint(victim, 100);

        // attacker front-runs: dumps A, moving the pool
        vm.startPrank(attacker);
        A.approve(address(p), 300);
        p.swapAToB(300, 0);
        vm.stopPrank();

        // victim swaps with a slippage floor of 90, unaware of the moved pool
        vm.startPrank(victim);
        A.approve(address(p), 100);
        uint256 before = B.balanceOf(victim);
        bool ok = true;
        try p.swapAToB(100, 90) {} catch { ok = false; }
        vm.stopPrank();

        uint256 got = B.balanceOf(victim) - before;
        if (ok) assertGe(got, 90, "minOut was not enforced (sandwich)");
    }
}
