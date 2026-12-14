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
        MockToken st = new MockToken();
        MockToken rw = new MockToken();
        Protocol p = new Protocol(address(st), address(rw));
        rw.mint(address(p), 10000);
        rw.mint(address(this), 1000);
        rw.approve(address(p), 1000);

        address attacker = address(0xA11CE);
        st.mint(attacker, 200);
        vm.startPrank(attacker);
        st.approve(address(p), 200);
        p.stake(100);
        vm.stopPrank();

        p.notifyReward(1000); // the protocol funds and distributes 1000 to a 100-stake pool

        vm.startPrank(attacker);
        p.stake(100);         // increase balance without settling rewardDebt
        uint256 before = rw.balanceOf(attacker);
        p.claim();
        uint256 claimed = rw.balanceOf(attacker) - before;
        vm.stopPrank();

        assertLe(claimed, 1000, "reward debt mismatch over-claimed rewards");
    }
}
