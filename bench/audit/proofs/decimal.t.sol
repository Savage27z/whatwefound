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
    int256 public answer; uint8 public dec;
    constructor(int256 a, uint8 d) { answer = a; dec = d; }
    function decimals() external view returns (uint8) { return dec; }
    function latestRoundData() external view returns (uint80, int256, uint256, uint256, uint80) {
        return (1, answer, block.timestamp, block.timestamp, 1);
    }
}

contract ResidualTest is Test {
    function test_normalisesDecimals() public {
        MockToken C = new MockToken(); MockToken S = new MockToken();
        MockAggregator agg = new MockAggregator(2000e8, 8); // $2000, 8 decimals
        Protocol p = new Protocol(address(agg), address(C), address(S));
        assertEq(p.price(), 2000e18, "8-dec feed not normalised");
        S.mint(address(p), 1_000_000e18);
        address attacker = address(0xA77);
        C.mint(attacker, 1e18);
        vm.startPrank(attacker);
        C.approve(address(p), 1e18);
        p.deposit(1e18);            // $2000 of collateral
        vm.expectRevert();
        p.borrow(1401e18);          // 70% = 1400
        p.borrow(1400e18);
        vm.stopPrank();
        assertEq(S.balanceOf(attacker), 1400e18);
    }
}
