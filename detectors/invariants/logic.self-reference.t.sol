// SPDX-License-Identifier: MIT
pragma solidity ^0.8.20;

import {Test} from "forge-std/Test.sol";

/// Single-asset "stablecoin" market: collateral and debt are the same token, so the health check
/// is circular and a flash loan can mint an unbacked position.
contract SelfRefMarket {
    mapping(address => uint256) public collateral; // token units
    mapping(address => uint256) public debt;       // same token units
    uint256 public pool = 10_000e18;

    function deposit(uint256 amt) external {
        collateral[msg.sender] += amt; // token already transferred in by the caller
        pool += amt;
    }

    // BUG SHAPE: same asset on both sides of the check
    function isSolvent(address who) public view returns (bool) {
        return collateral[who] * 1e18 >= debt[who] * 1e18;
    }

    function borrow(uint256 amt) external {
        require(isSolvent(msg.sender), "insolvent");
        require(amt * 100 <= collateral[msg.sender] * 80, "ltv");
        debt[msg.sender] += amt;
        pool -= amt;
    }
}

contract SelfRefHandler is Test {
    SelfRefMarket public market;
    uint256 public depositAmt;

    constructor(SelfRefMarket m) { market = m; }

    /// Scenario: borrow the same asset you deposited, then return the principal to the "flash"
    /// lender — the collateral stays posted while the borrowed funds leave.
    function flashRoundTrip(uint256 amt) public {
        amt = bound(amt, 1e18, 1000e18);
        uint256 flash = amt;                 // tokens lent by an external flash source
        market.deposit(flash);               // posted as collateral
        market.borrow((amt * 80) / 100);     // borrow the same asset against it
        market.pool();                       // no-op read to keep the scenario explicit
    }
}

contract SelfReferenceInvariantTest is Test {
    SelfRefMarket market;
    SelfRefHandler handler;

    function setUp() public {
        market = new SelfRefMarket();
        handler = new SelfRefHandler(market);
        targetContract(address(handler));
    }

    /// A position must never be openable when the collateral and the borrowed asset are the same
    /// token: the solvency check is circular and proves nothing about external value.
    function invariant_no_self_referential_position() public view {
        assertEq(market.debt(address(handler)), 0, "self-referential loan opened");
    }

    /// The pool must not end up holding collateral it minted against itself.
    function invariant_collateral_is_not_the_debt_asset() public view {
        assertEq(market.collateral(address(handler)), 0, "collateral denominated in the debt asset");
    }
}
