// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import "forge-std/Test.sol";
import "../src/Protocol.sol";

contract FeeToken is IFeeToken {
    mapping(address => uint256) public balanceOf;
    mapping(address => mapping(address => uint256)) public allowance;
    function mint(address to, uint256 amt) external { balanceOf[to] += amt; }
    function approve(address s, uint256 amt) external returns (bool) { allowance[msg.sender][s] = amt; return true; }
    function transferFrom(address f, address to, uint256 amt) external returns (bool) {
        allowance[f][msg.sender] -= amt;
        uint256 fee = amt / 100; // 1%
        balanceOf[f] -= amt;
        balanceOf[to] += amt - fee;
        return true;
    }
}

contract InvariantTest is Test {
    function test_AttackBlocked() public {
        FeeToken T = new FeeToken();
        Protocol p = new Protocol(address(T));
        T.mint(address(this), 1000);
        T.approve(address(p), 1000);

        p.deposit(100);

        assertGe(T.balanceOf(address(p)), p.totalAssets(), "vault credited more than it received (insolvent)");
    }
}
