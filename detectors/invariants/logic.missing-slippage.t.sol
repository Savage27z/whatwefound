// SPDX-License-Identifier: MIT
pragma solidity ^0.8.20;

import {Test} from "forge-std/Test.sol";

/// Constant-product pool (skewable by anyone) plus a router that swaps with minOut = 0.
contract PoolStub {
    uint256 public r0 = 1_000_000e18;
    uint256 public r1 = 1_000_000e18;

    function swap0For1(uint256 a0) external returns (uint256 out) {
        out = (r1 * a0) / (r0 + a0);
        r0 += a0;
        r1 -= out;
    }

    function quote(uint256 a0) external view returns (uint256) {
        return (r1 * a0) / (r0 + a0);
    }
}

contract RouterStub {
    PoolStub public pool;

    constructor(PoolStub p) {
        pool = p;
    }

    // BUG SHAPE: zero min-out, no deadline
    function swap(uint256 amtIn) external returns (uint256) {
        return pool.swap0For1(amtIn);
    }
}

contract SlippageHandler is Test {
    PoolStub public pool;
    RouterStub public router;
    uint256 public lastQuote;
    uint256 public lastRealized;

    constructor(PoolStub p, RouterStub r) {
        pool = p;
        router = r;
    }

    /// front-run, victim swap, back-run — all in one call so the quote/realised pair is coherent
    function sandwichedSwap(uint256 victimAmt, uint256 front, uint256 back) public {
        victimAmt = 5_000e18;
        front = bound(front, 1e18, 500_000e18);
        back = bound(back, 0, 500_000e18);
        lastQuote = pool.quote(victimAmt); // what the user was promised before the block
        pool.swap0For1(front); // front-run moves the price
        lastRealized = router.swap(victimAmt); // what they actually received
        pool.swap0For1(back);
    }
}

contract MissingSlippageInvariantTest is Test {
    PoolStub pool;
    RouterStub router;
    SlippageHandler handler;

    function setUp() public {
        pool = new PoolStub();
        router = new RouterStub(pool);
        handler = new SlippageHandler(pool, router);
        targetContract(address(handler));
    }

    /// A trade must never fill more than 5% below the pre-trade quote.
    function invariant_trade_within_tolerance_of_quote() public view {
        if (handler.lastQuote() == 0) return;
        assertGe(handler.lastRealized(), (handler.lastQuote() * 95) / 100, "sandwiched below tolerance");
    }
}
