// SPDX-License-Identifier: MIT
pragma solidity ^0.8.20;

import {Test} from "forge-std/Test.sol";

contract MockFeed {
    int256 public answer;
    uint256 public updatedAt;
    uint80 public roundId;

    function set(int256 a, uint256 ts) external { answer = a; updatedAt = ts; roundId++; }

    function latestRoundData() external view returns (uint80, int256, uint256, uint256, uint80) {
        return (roundId, answer, updatedAt - 1 hours, updatedAt, roundId);
    }
}

contract LendStub {
    MockFeed public feed;
    uint256 public constant HEARTBEAT = 1 hours;
    mapping(address => uint256) public collateral;

    constructor(MockFeed f) { feed = f; }

    // BUG SHAPE: no updatedAt check at all.
    function price() public view returns (uint256) {
        (, int256 a, , , ) = feed.latestRoundData();
        return uint256(a);
    }

    function deposit(uint256 amt) external { collateral[msg.sender] += amt; }

    function lastPriceTime() external view returns (uint256) {
        return feed.updatedAt();
    }

    // BUG SHAPE: the market stays open no matter how old the price is.
    function marketOpen() external pure returns (bool) {
        return true;
    }

    function borrowPower(address who) public view returns (uint256) {
        return (collateral[who] * price()) / 1e18;
    }
}

contract StaleHandler is Test {
    LendStub public market;
    MockFeed public feed;
    uint256 public depositAmt;

    constructor(LendStub m, MockFeed f) { market = m; feed = f; }

    function warpForward(uint256 secs) public { secs = bound(secs, 1, 30 days); vm.warp(block.timestamp + secs); }

    function setDeposit(uint256 amt) public { depositAmt = bound(amt, 0, 1000e18); }

    function act() public {
        market.deposit(depositAmt);
        market.borrowPower(address(this));
    }
}

contract StalePriceInvariantTest is Test {
    MockFeed feed;
    LendStub market;
    StaleHandler handler;

    function setUp() public {
        feed = new MockFeed();
        feed.set(2000e18, block.timestamp);
        market = new LendStub(feed);
        handler = new StaleHandler(market, feed);
        targetContract(address(handler));
    }

    /// A price older than the heartbeat must pause the market, not price collateral.
    function invariant_stale_price_pauses_market() public view {
        bool fresh = block.timestamp <= market.lastPriceTime() + market.HEARTBEAT();
        assertTrue(fresh || !market.marketOpen(), "market accepted a stale price");
    }
}
