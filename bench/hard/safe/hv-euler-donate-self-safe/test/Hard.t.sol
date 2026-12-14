// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import "forge-std/Test.sol";
import {Token, IToken} from "../src/Token.sol";
import {RiskEngine} from "../src/RiskEngine.sol";
import {Reserves} from "../src/Reserves.sol";
import {IOracle, Market} from "../src/Market.sol";

contract MockOracle {
    uint256 public price;

    constructor(uint256 p) {
        price = p;
    }
}

contract Liquidator {
    IToken dai;
    Market market;

    constructor(IToken _dai, Market _market) {
        dai = _dai;
        market = _market;
        dai.approve(address(_market), type(uint256).max);
    }

    function run(address who, uint256 funding, uint256 maxRepay) external {
        dai.transferFrom(msg.sender, address(this), funding);
        market.liquidate(who, maxRepay);
        dai.transfer(msg.sender, dai.balanceOf(address(this)));
    }
}

/// @notice Full strategy on a leveraged position: post, borrow, adjust the
///         position, clear it at the pool's own discount, and check that the
///         operator did not end up ahead of the capital it put in.
contract Hard is Test {
    Token dai;
    MockOracle oracle;
    RiskEngine risk;
    Reserves reserves;
    Market market;
    Liquidator helper;

    address supplier = address(0xBEEF);

    uint256 constant CAPITAL = 1_000_000e18;
    uint256 constant BORROW = 900_000e18;
    uint256 constant DONATE = 45_000e18;

    function setUp() public {
        dai = new Token("Dai Stablecoin", "DAI", 18);
        oracle = new MockOracle(1e18);
        risk = new RiskEngine();
        reserves = new Reserves();
        market = new Market(IToken(address(dai)), risk, reserves, IOracle(address(oracle)));
        helper = new Liquidator(IToken(address(dai)), market);

        dai.mint(supplier, 1_000_000e18);
        vm.startPrank(supplier);
        dai.approve(address(market), type(uint256).max);
        market.supply(1_000_000e18);
        vm.stopPrank();

        dai.mint(address(this), CAPITAL);
        dai.approve(address(market), type(uint256).max);
        dai.approve(address(helper), type(uint256).max);
    }

    function _attempt(address target, bytes memory data) internal returns (bool ok) {
        (ok,) = target.call(data);
    }

    function test_LiquidationDiscountNotSelfServable() public {
        uint256 start = dai.balanceOf(address(this));

        market.post(CAPITAL);
        market.borrow(BORROW);

        if (!_attempt(address(market), abi.encodeCall(Market.donateToReserves, (address(this), DONATE)))) {
            market.repay(BORROW);
            market.withdrawCollateral(CAPITAL);
            emit log("reserve donation rejected");
        } else {
            helper.run(address(this), BORROW, BORROW);
        }

        int256 profit = int256(dai.balanceOf(address(this))) - int256(start);
        emit log_named_int("operator profit", profit);
        emit log_named_uint("pool cash", dai.balanceOf(address(market)));
        emit log_named_uint("outstanding debt", market.debtOf(address(this)));

        assertLe(profit, 0, "operator cleared the position at a discount it should not have had");
    }
}
