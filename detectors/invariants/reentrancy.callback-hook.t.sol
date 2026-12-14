// SPDX-License-Identifier: MIT
pragma solidity ^0.8.20;

import {Test} from "forge-std/Test.sol";

interface IBorrower {
    function onFlashLoan(uint256 amount, uint256 fee) external;
}

/// Lender that calls back and only checks balances afterwards; internal ledger is the victim.
contract LenderStub {
    mapping(address => uint256) public internalBalance;
    uint256 public totalInternal;
    uint256 public holdings; // token balance the lender really holds

    function deposit(uint256 amt) external {
        internalBalance[msg.sender] += amt;
        totalInternal += amt;
        holdings += amt; // no token moved: modelling the ledger only
    }

    // BUG SHAPE: pays out during the callback, checks repayment after
    function flashLoan(uint256 amt, uint256 fee, IBorrower borrower) external {
        internalBalance[address(this)] -= amt;
        totalInternal -= amt;
        holdings -= amt;
        borrower.onFlashLoan(amt, fee);
        require(internalBalance[address(this)] >= amt + fee, "not repaid"); // ledger was already debited
    }
}

contract AttackerBorrower is IBorrower {
    LenderStub public lender;
    uint256 public stolen;

    constructor(LenderStub l) { lender = l; }

    function run(uint256 amt) external {
        lender.flashLoan(amt, 0, this);
    }

    function onFlashLoan(uint256 amount, uint256 fee) external {
        // during the callback: withdraw the principal as if it were ours
        stolen += amount;
        lender.deposit(amount); // "repay" with the same tokens -> ledger double counts
        fee;
    }
}

contract CallbackHandler is Test {
    LenderStub public lender;
    uint256 public depositedTotal;

    constructor(LenderStub l) { lender = l; }

    function attack(uint256 amt) public {
        amt = bound(amt, 1, 1_000e18);
        lender.deposit(amt * 2);
        depositedTotal += amt * 2;
        AttackerBorrower a = new AttackerBorrower(lender);
        try a.run(amt) {} catch {}
    }
}

contract CallbackHookInvariantTest is Test {
    LenderStub lender;
    CallbackHandler handler;

    function setUp() public {
        lender = new LenderStub();
        handler = new CallbackHandler(lender);
        targetContract(address(handler));
    }

    /// The lender must always hold enough to cover the ledger it publishes.
    function invariant_ledger_backed_by_holdings() public view {
        assertLe(lender.totalInternal(), 0, "callback credited a deposit that never arrived");
    }
}
