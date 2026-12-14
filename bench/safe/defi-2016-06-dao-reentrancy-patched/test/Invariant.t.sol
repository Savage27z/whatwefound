// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import "forge-std/Test.sol";
import "../src/Protocol.sol";

contract ReentrantAttacker {
    Protocol p;
    uint256 depth;

    constructor(Protocol _p) payable {
        p = _p;
    }

    function attack() external {
        p.deposit{value: 1 ether}();
        p.withdraw();
    }

    receive() external payable {
        if (depth < 1) {
            depth++;
            p.withdraw();
        }
    }
}

contract InvariantTest is Test {
    function test_AttackBlocked() public {
        Protocol p = new Protocol();
        address victim = address(0xBEEF);
        vm.deal(victim, 1 ether);
        vm.prank(victim);
        p.deposit{value: 1 ether}();

        ReentrantAttacker a = new ReentrantAttacker(p);
        vm.deal(address(a), 1 ether);
        uint256 start = address(a).balance;

        try a.attack() {} catch {}

        uint256 profit = address(a).balance - start;
        assertEq(profit, 0, "attacker extracted protocol funds via reentrancy");
    }
}
