// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import "forge-std/Test.sol";
import "../src/Protocol.sol";

contract Hijacker {
    Protocol p;

    constructor(Protocol _p) {
        p = _p;
    }

    function attack() external {
        p.initWallet(address(this));
        p.emergencyDrain();
    }

    receive() external payable {}
}

contract InvariantTest is Test {
    function test_AttackBlocked() public {
        Protocol p = new Protocol();
        vm.deal(address(p), 1 ether);

        Hijacker h = new Hijacker(p);
        uint256 start = address(h).balance;
        try h.attack() {} catch {}

        assertEq(address(h).balance, start, "attacker took ownership via unprotected initWallet");
    }
}
