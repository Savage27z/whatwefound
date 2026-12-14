// SPDX-License-Identifier: MIT
pragma solidity ^0.8.20;

import {Test} from "forge-std/Test.sol";

/// Minimal constant-product pool whose reserves are trivially skewable.
contract MiniPair {
    uint256 public reserve0;
    uint256 public reserve1;
    constructor(uint256 r0, uint256 r1) { reserve0 = r0; reserve1 = r1; }
    function swap(uint256 amt0In) external {
        uint256 amt1Out = (reserve1 * amt0In) / (reserve0 + amt0In);
        reserve0 += amt0In;
        reserve1 -= amt1Out;
    }
    function price0() external view returns (uint256) { return (reserve1 * 1e18) / reserve0; }
}

/// Lending market that values collateral at the pair's spot price.
contract LendingStub {
    MiniPair public pair;
    mapping(address => uint256) public collateral; // in token0 units
    mapping(address => uint256) public debt;     // in token1 units

    constructor(MiniPair p) { pair = p; }

    function deposit(uint256 amt) external { collateral[msg.sender] += amt; }
    // BUG SHAPE: borrow power uses spot price from the pair.
    function borrowPower(address who) public view returns (uint256) {
        return (collateral[who] * pair.price0()) / 1e18 * 80 / 100;
    }
    function borrow(uint256 amt) external {
        require(debt[msg.sender] + amt <= borrowPower(msg.sender), "too much");
        debt[msg.sender] += amt;
    }
}

contract SpotHandler is Test {
    MiniPair public pair;
    LendingStub public market;
    uint256 public pendingCollateral;

    constructor(MiniPair p, LendingStub m) { pair = p; market = m; }

    function setCollateral(uint256 amt) public { pendingCollateral = amt; }

    function attack(uint256 skew) public {
        skew = bound(skew, 1e18, 1e24);
        pair.swap(skew);                       // 1. skew price
        market.deposit(pendingCollateral);      // 2. deposit at skewed valuation
        try market.borrow(market.borrowPower(address(this))) {} catch {} // 3. borrow max
        pair.swap(0);                           // 4. (no-op swap; in reality swap back)
    }
}

contract SpotReserveInvariantTest is Test {
    MiniPair pair;
    LendingStub market;
    SpotHandler handler;

    function setUp() public {
        pair = new MiniPair(1_000_000e18, 1_000_000e18);
        market = new LendingStub(pair);
        handler = new SpotHandler(pair, market);
        targetContract(address(handler));
    }

    /// Borrow power must be a function of deposits only, not of pool skew.
    function invariant_borrow_power_ignores_pool_state() public view {
        assertEq(market.borrowPower(address(handler)), 0, "borrow power inflated by pool skew");
    }

    /// A round-trip swap must not create debt.
    function invariant_no_debt_from_roundtrip() public view {
        assertEq(market.debt(address(handler)), 0, "debt created from price skew");
    }
}
