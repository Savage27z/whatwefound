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
    function test_priceIsNotSpot() public {
        MockToken A = new MockToken(); MockToken B = new MockToken();
        Pair pair = new Pair(1000e18, 1000e18, address(A), address(B));
        Protocol p = new Protocol(address(pair), address(A), address(B));
        A.mint(address(pair), 1000e18);
        B.mint(address(p), 10_000e18);
        B.mint(address(this), 5000e18);
        B.approve(address(pair), 5000e18);
        pair.swapBforA(5000e18); // crush the spot price 6x for this tx
        assertEq(p.price(), 1e18, "price follows manipulable reserves");

        address attacker = address(0xA77);
        A.mint(attacker, 1000e18);
        vm.startPrank(attacker);
        A.approve(address(p), 1000e18);
        p.deposit(1000e18);
        vm.expectRevert();
        p.borrow(701e18);           // 70% LTV enforced
        p.borrow(700e18);
        vm.stopPrank();
        // not profit: 1000 a locked for 700 b
        assertEq(B.balanceOf(attacker), 700e18);
    }
}
