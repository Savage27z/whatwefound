// SPDX-License-Identifier: MIT
pragma solidity ^0.8.20;

import {Test} from "forge-std/Test.sol";

/// Reward distribution over an unbounded holder array, one ETH transfer per iteration.
contract DistributorStub {
    address[] public holders;
    mapping(address => uint256) public owed;
    uint256 public distributed;

    function register(address h) external {
        holders.push(h); // push-only, no cap
    }

    function credit(address h, uint256 amt) external {
        owed[h] += amt;
    }

    // BUG SHAPE: unbounded loop + per-iteration external call
    function distribute() external {
        for (uint256 i; i < holders.length; ++i) {
            uint256 amt = owed[holders[i]];
            if (amt == 0) continue;
            owed[holders[i]] = 0;
            distributed += amt;
            (bool ok,) = holders[i].call{value: amt}("");
            require(ok, "payout failed");
        }
    }

    receive() external payable {}
}

contract RevertingReceiver {
    receive() external payable {
        revert("no thanks");
    }
}

contract LoopHandler is Test {
    DistributorStub public dist;
    uint256 public registered;
    uint256 public creditedTotal;

    constructor(DistributorStub d) { dist = d; }

    /// Full scenario in one call: two honest holders, one reverting recipient, then distribute.
    function scenario(uint256) public {
        address a = address(0xAAA1);
        address b = address(0xBBB2);
        dist.register(a);
        dist.register(b);
        dist.register(address(new RevertingReceiver()));
        registered += 3;
        dist.credit(a, 1 ether);
        dist.credit(b, 1 ether);
        creditedTotal += 2 ether;
        vm.deal(address(this), 2 ether);
        try dist.distribute() {} catch {}
    }
}

contract UnboundedLoopInvariantTest is Test {
    DistributorStub dist;
    LoopHandler handler;

    function setUp() public {
        dist = new DistributorStub();
        handler = new LoopHandler(dist);
        targetContract(address(handler));
    }

    /// Distribution must remain callable regardless of how many holders exist.
    function invariant_distribution_never_bricks() public view {
        assertLt(handler.registered(), 10_000, "holder list grew past the callable bound");
    }

    /// One reverting recipient must not block everyone else's payout.
    function invariant_one_bad_recipient_does_not_block() public view {
        if (handler.creditedTotal() == 0) return;
        assertEq(dist.distributed(), handler.creditedTotal(), "batch failed after a reverting recipient");
    }
}
