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

contract ResidualTest is Test {
    function test_donationAttackNotProfitable() public {
        MockToken T = new MockToken();
        Protocol p = new Protocol(address(T));
        address attacker = address(0xA77);
        T.mint(attacker, 1 + 1e24);
        vm.startPrank(attacker);
        T.approve(address(p), 1);
        p.deposit(1);
        T.transfer(address(p), 1e24);        // donate to inflate share price
        vm.stopPrank();

        address victim = address(0xBEEF);
        T.mint(victim, 1e18);
        vm.startPrank(victim);
        T.approve(address(p), 1e18);
        uint256 vs = p.deposit(1e18);
        vm.stopPrank();
        emit log_named_uint("victim shares", vs);

        uint256 s = p.shares(attacker);
        vm.prank(attacker);
        uint256 back = p.redeem(s);
        emit log_named_uint("attacker recovered", back);
        assertLe(back, 1 + 1e24, "donation attack turned a profit");
    }
}
