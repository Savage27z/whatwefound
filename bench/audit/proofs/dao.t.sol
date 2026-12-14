// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;
import "forge-std/Test.sol";
import "../src/Protocol.sol";

contract Reenter {
    Protocol p; uint256 public depth;
    constructor(Protocol _p) payable { p = _p; }
    function attack() external payable { p.deposit{value: msg.value}(); p.withdraw(); }
    receive() external payable { if (depth < 5) { depth++; p.withdraw(); } }
}

contract ResidualTest is Test {
    function test_reentrancyBlocked() public {
        Protocol p = new Protocol();
        address victim = address(0xBEEF);
        vm.deal(victim, 10e18);
        vm.prank(victim); p.deposit{value: 10e18}();
        Reenter r = new Reenter(p);
        vm.deal(address(this), 1e18);
        try r.attack{value: 1e18}() {} catch {}
        assertEq(address(r).balance, 0, "attacker contract drained anything");
        assertEq(p.balances(victim), 10e18, "victim balance disturbed");
    }
}
