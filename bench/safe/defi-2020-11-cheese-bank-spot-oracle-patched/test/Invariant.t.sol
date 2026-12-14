// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import "forge-std/Test.sol";
import "../src/Protocol.sol";

contract MockToken is IERC20 {
    string public name;
    string public symbol;
    uint8 public decimals = 18;
    uint256 public totalSupply;
    mapping(address => uint256) public balanceOf;
    mapping(address => mapping(address => uint256)) public allowance;

    constructor(string memory n) { name = n; symbol = n; }
    function mint(address to, uint256 amt) external { balanceOf[to] += amt; totalSupply += amt; }
    function approve(address s, uint256 amt) external returns (bool) { allowance[msg.sender][s] = amt; return true; }
    function transfer(address to, uint256 amt) external returns (bool) {
        balanceOf[msg.sender] -= amt; balanceOf[to] += amt; return true;
    }
    function transferFrom(address f, address to, uint256 amt) external returns (bool) {
        allowance[f][msg.sender] -= amt; balanceOf[f] -= amt; balanceOf[to] += amt; return true;
    }
}

contract Swapper {
    Protocol p; Pair pair; MockToken a; MockToken b;
    constructor(Protocol _p, Pair _pair, MockToken _a, MockToken _b) { p = _p; pair = _pair; a = _a; b = _b; }
    function attack() external {
        b.approve(address(pair), 1000);
        pair.swapBforA(1000);
        uint256 got = a.balanceOf(address(this));
        a.approve(address(p), got);
        p.deposit(got);
        p.borrow(1400);
    }
}

contract InvariantTest is Test {
    function test_AttackBlocked() public {
        MockToken A = new MockToken("A");
        MockToken B = new MockToken("B");
        Pair pair = new Pair(1000, 1000, address(A), address(B));
        Protocol p = new Protocol(address(pair), address(A), address(B));
        A.mint(address(pair), 1000);
        B.mint(address(pair), 1000);
        B.mint(address(p), 500000);

        Swapper s = new Swapper(p, pair, A, B);
        B.mint(address(s), 1000);
        uint256 start = B.balanceOf(address(s));

        try s.attack() {} catch {}

        uint256 profit = B.balanceOf(address(s)) - start;
        assertLe(profit, 0, "manipulated spot price yielded risk-free borrow");
    }
}
