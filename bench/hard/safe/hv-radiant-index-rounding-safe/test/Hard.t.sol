// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import "forge-std/Test.sol";
import {Token} from "../src/Token.sol";
import {IToken, RateModel} from "../src/RateModel.sol";
import {IFeed, PriceOracle} from "../src/PriceOracle.sol";
import {LendingMarket} from "../src/LendingMarket.sol";

contract MockFeed {
    int256 public answer;
    uint8 public decimals = 8;

    constructor(int256 a) {
        answer = a;
    }

    function latestAnswer() external view returns (int256) {
        return answer;
    }
}

/// @notice Supplier round trip against a market whose index was imported at
///         listing. The test drives the full sequence and asserts that no
///         sequence of supply/withdraw calls can leave the caller richer than
///         the pool's own accounting says it should be.
contract Hard is Test {
    Token usdc;
    RateModel model;
    PriceOracle oracle;
    LendingMarket market;

    address treasury = address(0x7);

    uint256 constant INDEX = 2.7e38; // ray
    uint256 constant LEGACY_CASH = 1_500_000e6;
    uint256 constant LEGACY_SCALED = 5;
    uint256 constant WORKING = 543_000e6;
    uint256 constant OUT = 407_700e6;
    uint256 constant BACK = 271_800e6;
    uint256 constant CYCLES = 10;

    function setUp() public {
        usdc = new Token("USD Coin", "USDC", 6);
        model = new RateModel();
        oracle = new PriceOracle();
        oracle.setFeed(address(usdc), IFeed(address(new MockFeed(1e8))), 1 days);

        usdc.mint(treasury, LEGACY_CASH);

        vm.startPrank(treasury);
        market = new LendingMarket(IToken(address(usdc)), model, oracle, INDEX);
        usdc.approve(address(market), LEGACY_CASH);
        market.importSupplyBook(LEGACY_CASH, LEGACY_SCALED, INDEX);
        vm.stopPrank();

        usdc.mint(address(this), WORKING);
        usdc.approve(address(market), type(uint256).max);
    }

    function _attempt(address target, bytes memory data) internal returns (bool ok) {
        (ok,) = target.call(data);
    }

    function test_SupplierCannotOutrunIndex() public {
        uint256 before = usdc.balanceOf(address(this)) + market.balanceOf(address(this));
        uint256 poolBefore = market.cash();

        market.deposit(WORKING);

        for (uint256 i = 0; i < CYCLES; i++) {
            if (!_attempt(address(market), abi.encodeCall(LendingMarket.withdraw, (OUT)))) break;
            if (!_attempt(address(market), abi.encodeCall(LendingMarket.deposit, (BACK)))) break;
        }

        uint256 afterBal = usdc.balanceOf(address(this)) + market.balanceOf(address(this));
        emit log_named_uint("cash now", usdc.balanceOf(address(this)));
        emit log_named_uint("claim now", market.balanceOf(address(this)));
        emit log_named_uint("pool cash before", poolBefore);
        emit log_named_uint("pool cash after", market.cash());

        assertLe(
            afterBal,
            before,
            "supplier ended richer than the pool's accounting allows"
        );
    }
}
