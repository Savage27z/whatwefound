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

contract MockAggregator is Aggregator {
    int256 public answer; uint256 public updatedAt;
    constructor(int256 a, uint256 t) { answer = a; updatedAt = t; }
    function set(int256 a, uint256 t) external { answer = a; updatedAt = t; }
    function latestRoundData() external view returns (uint80, int256, uint256, uint256, uint80) {
        return (1, answer, updatedAt, updatedAt, 1);
    }
}

contract ResidualTest is Test {
    function test_stalePriceRejected() public {
        vm.warp(1_700_000_000);
        MockToken C = new MockToken(); MockToken S = new MockToken();
        MockAggregator agg = new MockAggregator(2000e8, block.timestamp);
        Protocol p = new Protocol(address(agg), address(C), address(S));
        S.mint(address(p), 1_000_000);
        agg.set(2000e8, block.timestamp - 2 hours);
        vm.expectRevert();
        p.price();
        agg.set(2000e8, block.timestamp);
        assertEq(p.price(), 2000e18);
    }
}
