// SPDX-License-Identifier: MIT
pragma solidity ^0.8.20;

import {Test} from "forge-std/Test.sol";

/// Refund contract that reverts the whole batch when one participant cannot receive ETH.
contract RefundStub {
    address[] public participants;
    mapping(address => uint256) public owed;
    uint256 public refunded;

    function join() external payable {
        participants.push(msg.sender);
        owed[msg.sender] += msg.value;
    }

    // BUG SHAPE: reverts the batch on one bad recipient
    function refundAll() external {
        for (uint256 i; i < participants.length; ++i) {
            address p = participants[i];
            uint256 amt = owed[p];
            if (amt == 0) continue;
            owed[p] = 0;
            refunded += amt;
            (bool ok,) = payable(p).call{value: amt}("");
            require(ok, "refund failed");
        }
    }

    receive() external payable {}
}

contract Griefer {
    function join(address target) external payable {
        (bool ok,) = target.call{value: msg.value}(abi.encodeWithSignature("join()"));
        require(ok, "join failed");
    }

    receive() external payable {
        revert("blocked");
    }
}

contract GriefHandler is Test {
    RefundStub public refunds;
    Griefer public griefer;
    uint256 public honestJoins;

    constructor(RefundStub r, Griefer g) { refunds = r; griefer = g; }

    /// Full scenario in one call: honest user joins, griefer joins, refund is attempted.
    function scenario(uint256) public {
        vm.deal(address(this), 1 ether);
        refunds.join{value: 0.1 ether}();
        honestJoins++;
        vm.deal(address(griefer), 1 ether);
        griefer.join{value: 0.1 ether}(address(refunds));
        try refunds.refundAll() {} catch {}
    }
}

contract GriefingInvariantTest is Test {
    RefundStub refunds;
    Griefer griefer;
    GriefHandler handler;

    function setUp() public {
        refunds = new RefundStub();
        griefer = new Griefer();
        handler = new GriefHandler(refunds, griefer);
        targetContract(address(handler));
    }

    /// Honest participants must be able to get their money back even if one participant blocks.
    function invariant_honest_users_can_always_exit() public view {
        if (handler.honestJoins() == 0) return;
        assertGt(refunds.refunded(), 0, "batch refund bricked by a single griefer");
    }
}
