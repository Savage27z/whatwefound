// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import "forge-std/Test.sol";
import "../src/Protocol.sol";

contract MockToken is IERC20 {
    mapping(address => uint256) public balanceOf;
    mapping(address => mapping(address => uint256)) public allowance;
    constructor() {}
    function mint(address to, uint256 amt) external { balanceOf[to] += amt; }
    function approve(address s, uint256 amt) external returns (bool) { allowance[msg.sender][s] = amt; return true; }
    function transfer(address to, uint256 amt) external returns (bool) { balanceOf[msg.sender] -= amt; balanceOf[to] += amt; return true; }
    function transferFrom(address f, address to, uint256 amt) external returns (bool) { allowance[f][msg.sender] -= amt; balanceOf[f] -= amt; balanceOf[to] += amt; return true; }
}

contract MockAggregator is Aggregator {
    int256 public answer;
    uint256 public updatedAt;
    constructor(int256 a, uint256 t) { answer = a; updatedAt = t; }
    function set(int256 a, uint256 t) external { answer = a; updatedAt = t; }
    function latestRoundData() external view returns (uint80, int256, uint256, uint256, uint80) {
        return (1, answer, updatedAt, updatedAt, 1);
    }
}

contract Borrower {
    Protocol p; MockToken c;
    constructor(Protocol _p, MockToken _c) { p = _p; c = _c; }
    function attack(uint256 amt) external {
        c.approve(address(p), 1e18);
        p.deposit(1e18);
        p.borrow(amt);
    }
}

contract InvariantTest is Test {
    function test_AttackBlocked() public {
        MockToken C = new MockToken();
        MockToken S = new MockToken();
        MockAggregator agg = new MockAggregator(2000e8, block.timestamp);
        Protocol p = new Protocol(address(agg), address(C), address(S));
        S.mint(address(p), 1400);
        C.mint(address(p), 0);

        // price is now very old
        vm.warp(block.timestamp + 100 days);
        agg.set(2000e8, block.timestamp - 100 days);

        Borrower b = new Borrower(p, C);
        C.mint(address(b), 1e18);
        uint256 before = S.balanceOf(address(p));
        try b.attack(1400) {} catch {}

        assertEq(S.balanceOf(address(p)), before, "protocol lent against a stale price");
    }
}
