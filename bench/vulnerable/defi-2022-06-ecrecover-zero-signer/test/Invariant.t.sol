// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import "forge-std/Test.sol";
import "../src/Protocol.sol";

contract MockToken is IERC20 {
    mapping(address => uint256) public balanceOf;
    function mint(address to, uint256 amt) external { balanceOf[to] += amt; }
    function transfer(address to, uint256 amt) external returns (bool) { balanceOf[msg.sender] -= amt; balanceOf[to] += amt; return true; }
}

contract Claimer {
    Protocol p;
    constructor(Protocol _p) { p = _p; }
    function attack() external { p.claim(27, bytes32(0), bytes32(0)); }
}

contract InvariantTest is Test {
    function test_AttackBlocked() public {
        MockToken T = new MockToken();
        Protocol p = new Protocol(address(0x1234), address(T));
        T.mint(address(p), 1000);

        Claimer c = new Claimer(p);
        uint256 before = T.balanceOf(address(c));
        try c.attack() {} catch {}

        assertEq(T.balanceOf(address(c)), before, "junk signature (zero signer) authorised claim");
    }
}
