// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;
import "forge-std/Test.sol";
import "../src/Protocol.sol";

contract Rejector {
    Protocol p;
    constructor(Protocol _p) payable { p = _p; }
    function put() external payable { p.deposit{value: msg.value}(); }
    receive() external payable { revert("no"); }
}

contract ResidualTest is Test {
    function test_loopSurvivesRevertingHolder() public {
        Protocol p = new Protocol();
        Rejector r = new Rejector(p);
        r.put{value: 1}();
        address good = address(0xBEEF);
        vm.deal(good, 5e18);
        vm.prank(good); p.deposit{value: 5e18}();
        p.withdrawAll();
        emit log_named_uint("good paid", good.balance);
        assertEq(good.balance, 5e18, "reverting holder bricked payouts");
    }
}
