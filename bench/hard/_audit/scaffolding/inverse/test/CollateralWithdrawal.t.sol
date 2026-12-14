// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import "forge-std/Test.sol";
import {Token, IToken} from "../src/Token.sol";
import {TriPool} from "../src/TriPool.sol";
import {IOracle, LPOracle} from "../src/LPOracle.sol";
import {Market} from "../src/Market.sol";

contract MockPrices {
    mapping(address => uint256) public price;

    function set(address asset, uint256 p) external {
        price[asset] = p;
    }
}

/// @notice Scaffolding probe: collateral leaves the market with no look at the
///         debt it secures, so a borrower can post LP, draw against it and then
///         walk the same LP back out, leaving the loan unbacked.
///         Expectation: FAILS on the pre-patch sources (the LP walks out),
///         PASSES once the market re-checks health on the post-debit position.
contract CollateralWithdrawal is Test {
    Token tokenA;
    Token tokenB;
    MockPrices prices;
    TriPool pool;
    LPOracle oracle;
    Market market;

    address supplier = address(0xBEEF);
    address borrower = address(0xB0B);

    uint256 constant POOL_DEPTH = 100_000e18;
    uint256 constant SUPPLY = 50_000e18;
    uint256 constant LP_A = 1_000e18;
    uint256 constant LP_B = 1_000e18;

    function setUp() public {
        tokenA = new Token("USD Base", "A", 18);
        tokenB = new Token("Volatile Base", "B", 18);
        prices = new MockPrices();
        prices.set(address(tokenA), 1e18);
        prices.set(address(tokenB), 1e18);

        pool = new TriPool(IToken(address(tokenA)), IToken(address(tokenB)));
        oracle = new LPOracle(pool, IOracle(address(prices)));
        market = new Market(IToken(address(tokenA)), pool, oracle);

        tokenA.mint(supplier, POOL_DEPTH + SUPPLY);
        tokenB.mint(supplier, POOL_DEPTH);
        vm.startPrank(supplier);
        tokenA.approve(address(pool), type(uint256).max);
        tokenB.approve(address(pool), type(uint256).max);
        tokenA.approve(address(market), type(uint256).max);
        pool.addLiquidity(POOL_DEPTH, POOL_DEPTH);
        market.supply(SUPPLY);
        vm.stopPrank();

        tokenA.mint(borrower, LP_A);
        tokenB.mint(borrower, LP_B);
        vm.startPrank(borrower);
        tokenA.approve(address(pool), type(uint256).max);
        tokenB.approve(address(pool), type(uint256).max);
        pool.approve(address(market), type(uint256).max);
        vm.stopPrank();
    }

    function _openPosition() internal returns (uint256 lp) {
        vm.startPrank(borrower);
        lp = pool.addLiquidity(LP_A, LP_B);
        market.depositCollateral(lp);
        market.borrow(market.borrowCapacity(borrower) / 2);
        vm.stopPrank();
    }

    function test_CollateralCannotBeWithdrawnUnderDebt() public {
        uint256 lp = _openPosition();
        uint256 debt = market.debt(borrower);
        assertGt(debt, 0, "position opened without debt");

        vm.prank(borrower);
        try market.withdrawCollateral(lp) {}
        catch {}

        emit log_named_uint("debt", market.debt(borrower));
        emit log_named_uint("collateral held", market.collateral(borrower));
        emit log_named_uint("borrower lp wallet", pool.balanceOf(borrower));

        assertFalse(
            market.debt(borrower) > 0 && market.collateral(borrower) == 0,
            "the borrow outlived the collateral that secured it"
        );
        assertEq(market.collateral(borrower), lp, "the collateral did not stay in the market");
    }

    function test_WithdrawalWithinCapacityStillSettles() public {
        uint256 lp = _openPosition();
        uint256 slice = lp / 10;

        vm.prank(borrower);
        market.withdrawCollateral(slice);

        emit log_named_uint("collateral held", market.collateral(borrower));
        emit log_named_uint("borrower lp wallet", pool.balanceOf(borrower));

        assertEq(market.collateral(borrower), lp - slice, "a healthy withdrawal was refused");
        assertEq(pool.balanceOf(borrower), slice, "the withdrawn LP did not reach the borrower");
    }
}
