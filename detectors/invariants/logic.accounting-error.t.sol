// SPDX-License-Identifier: MIT
pragma solidity ^0.8.20;

import {Test} from "forge-std/Test.sol";

/// Lending stub: `totalBorrows` is incremented on borrow but never decremented on repay.
contract MarketStub {
    uint256 public cash = 1_000_000e18;
    uint256 public totalBorrows;
    mapping(address => uint256) public debt;

    function borrow(uint256 amt) external {
        cash -= amt;
        debt[msg.sender] += amt;
        totalBorrows += amt;
    }

    // BUG SHAPE: missing `totalBorrows -= amt;`
    function repay(uint256 amt) external {
        debt[msg.sender] -= amt;
        cash += amt;
    }

    function liquidate(address who, uint256 amt) external {
        debt[who] -= amt;
        cash += amt; // also missing totalBorrows decrement (second leak)
    }

    function accountingGap() external view returns (uint256) {
        uint256 sumDebt;
        // handler + attacker accounts only; a real invariant iterates all accounts
        sumDebt = debt[msg.sender];
        return totalBorrows > sumDebt ? totalBorrows - sumDebt : sumDebt - totalBorrows;
    }
}

contract AccountingHandler is Test {
    MarketStub public market;
    uint256 public lastBorrow;

    constructor(MarketStub m) { market = m; }

    function borrow(uint256 amt) public {
        amt = bound(amt, 1, 1000e18);
        market.borrow(amt);
        lastBorrow += amt;
    }

    function repay(uint256 amt) public {
        amt = bound(amt, 1, lastBorrow);
        try market.repay(amt) {} catch {}
        lastBorrow -= amt;
    }
}

contract AccountingInvariantTest is Test {
    MarketStub market;
    AccountingHandler handler;

    function setUp() public {
        market = new MarketStub();
        handler = new AccountingHandler(market);
        targetContract(address(handler));
    }

    /// the aggregate must equal the sum of per-account debt at all times
    function invariant_total_borrows_matches_sum() public view {
        assertEq(market.totalBorrows(), market.debt(address(handler)), "totalBorrows drifted from sum(debt)");
    }

    /// cash + borrows must equal the original principal pool
    function invariant_cash_plus_borrows_constant() public view {
        assertEq(market.cash() + market.totalBorrows(), 1_000_000e18, "principal was created or destroyed");
    }
}
