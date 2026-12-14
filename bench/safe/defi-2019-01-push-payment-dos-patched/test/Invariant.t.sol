// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import "forge-std/Test.sol";
import "../src/Protocol.sol";

contract Griefer {
    Protocol p;
    constructor(Protocol _p) { p = _p; }
    function join() external payable { p.deposit{value: 1}(); }
    receive() external payable { revert("no"); }
}

contract InvariantTest is Test {
    function test_AttackBlocked() public {
        Protocol p = new Protocol();
        Griefer g = new Griefer(p);
        g.join{value: 1}(); // attacker becomes a holder that rejects Ether

        address victim = address(0xBEEF);
        vm.deal(victim, 1 ether);
        vm.prank(victim);
        p.deposit{value: 1 ether}();

        bool ok = true;
        vm.prank(victim);
        try p.withdrawAll() {} catch { ok = false; }

        assertTrue(ok, "one reverting holder blocked all withdrawals");
    }
}
