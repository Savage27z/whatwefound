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
        T.mint(address(p), 1_000_000e18);

        // the attacker's own account is authorised for only 100 tokens
        p.authorize(address(this), 100e18);

        bytes32[] memory empty = new bytes32[](0);
        uint256 start = T.balanceOf(address(this));
        try p.claim(address(this), 1_000_000e18, empty) {} catch {}

        assertLe(T.balanceOf(address(this)) - start, 100e18, "merkle leaf did not bind the amount");
    }
}
