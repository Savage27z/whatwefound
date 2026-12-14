// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import "forge-std/Test.sol";
import "../src/Protocol.sol";

contract DcallAttacker {
    Protocol p;
    Evil e;

    constructor(Protocol _p, Evil _e) {
        p = _p;
        e = _e;
    }

    function attack() external {
        p.execute(address(e), abi.encodeWithSignature("pwn()"));
    }

    receive() external payable {}
}

contract InvariantTest is Test {
    function test_AttackBlocked() public {
        Protocol p = new Protocol();
        vm.deal(address(p), 1 ether);

        DcallAttacker a = new DcallAttacker(p, new Evil());
        uint256 start = address(a).balance;
        try a.attack() {} catch {}

        assertEq(address(a).balance, start, "arbitrary delegatecall drained protocol");
    }
}
