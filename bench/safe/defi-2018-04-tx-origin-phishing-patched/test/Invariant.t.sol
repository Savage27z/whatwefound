// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import "forge-std/Test.sol";
import "../src/Protocol.sol";

contract Thief {
    Protocol p;
    constructor(Protocol _p) { p = _p; }
    function pull() external { p.withdraw(); }
    receive() external payable {}
}

contract InvariantTest is Test {
    function test_AttackBlocked() public {
        Protocol p = new Protocol(); // owner == this test contract
        vm.deal(address(p), 1 ether);

        Thief t = new Thief(p);
        uint256 start = address(t).balance;
        // the owner (this test contract / tx.origin) is tricked into calling the thief
        vm.prank(address(this), address(this));
        try t.pull() {} catch {}

        assertEq(address(t).balance, start, "tx.origin auth let a phishing contract drain the wallet");
    }
}
