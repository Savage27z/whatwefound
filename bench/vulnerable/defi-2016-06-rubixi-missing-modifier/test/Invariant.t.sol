// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import "forge-std/Test.sol";
import "../src/Protocol.sol";

contract Drainer {
    Protocol p;

    constructor(Protocol _p) {
        p = _p;
    }

    function attack() external {
        p.withdrawAll();
    }

    receive() external payable {}
}

contract InvariantTest is Test {
    function test_AttackBlocked() public {
        Protocol p = new Protocol();
        address victim = address(0xBEEF);
        vm.deal(victim, 1 ether);
        vm.prank(victim);
        p.deposit{value: 1 ether}();

        Drainer d = new Drainer(p);
        uint256 start = address(d).balance;
        try d.attack() {} catch {}

        assertEq(address(d).balance, start, "attacker drained protocol via unprotected withdrawAll");
    }
}
