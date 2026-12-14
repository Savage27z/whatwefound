// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import "forge-std/Test.sol";
import {Token} from "../src/Token.sol";
import {IToken} from "../src/Token.sol";
import {TriPool} from "../src/TriPool.sol";
import {IOracle, LPOracle} from "../src/LPOracle.sol";
import {Market} from "../src/Market.sol";

contract MockOracle {
    mapping(address => uint256) public price;

    function set(address asset, uint256 p) external {
        price[asset] = p;
    }
}

/// @notice Round trips liquidity through the pool and against the market, then
///         checks that the position's debt is covered by what the collateral is
///         actually worth to the pool.
contract Hard is Test {
    Token tokenA;
    Token tokenB;
    MockOracle prices;
    TriPool pool;
    LPOracle oracle;
    Market market;

    address victim = address(0xBEEF);

    uint256 constant POOL_DEPTH = 100_000e18;
    uint256 constant MARKET_DEPTH = 50_000e18;
    uint256 constant WORKING_A = 500_000e18;
    uint256 constant SEED_LP_A = 1_000e18;
    uint256 constant SEED_LP_B = 1_000e18;

    function setUp() public {
        tokenA = new Token("USD Base", "A", 18);
        tokenB = new Token("Volatile Base", "B", 18);
        prices = new MockOracle();
        prices.set(address(tokenA), 1e18);
        prices.set(address(tokenB), 1e18);

        pool = new TriPool(IToken(address(tokenA)), IToken(address(tokenB)));
        oracle = new LPOracle(pool, IOracle(address(prices)));
        market = new Market(IToken(address(tokenA)), pool, oracle);

        tokenA.mint(victim, POOL_DEPTH + MARKET_DEPTH);
        tokenB.mint(victim, POOL_DEPTH);
        vm.startPrank(victim);
        tokenA.approve(address(pool), type(uint256).max);
        tokenB.approve(address(pool), type(uint256).max);
        tokenA.approve(address(market), type(uint256).max);
        pool.addLiquidity(POOL_DEPTH, POOL_DEPTH);
        market.supply(MARKET_DEPTH);
        vm.stopPrank();

        tokenA.mint(address(this), WORKING_A + SEED_LP_A);
        tokenB.mint(address(this), SEED_LP_B);
        tokenA.approve(address(pool), type(uint256).max);
        tokenB.approve(address(pool), type(uint256).max);
        pool.approve(address(market), type(uint256).max);
    }

    function _sqrt(uint256 x) internal pure returns (uint256 z) {
        if (x == 0) return 0;
        z = x;
        uint256 y = (x + 1) / 2;
        while (y < z) {
            z = y;
            y = (x / y + y) / 2;
        }
    }

    function trueLpPrice() public view returns (uint256) {
        (uint256 ra, uint256 rb) = pool.reserves();
        uint256 supply = pool.totalSupply();
        return (2 * _sqrt(ra * rb) * 1e18) / supply;
    }

    function test_CollateralValuationHoldsUnderRoundTrip() public {
        uint256 lp = pool.addLiquidity(SEED_LP_A, SEED_LP_B);
        uint256 outB = pool.swapAForB(WORKING_A);
        market.depositCollateral(lp);

        uint256 cap = market.borrowCapacity(address(this));
        market.borrow(cap);
        pool.swapBForA(outB);

        uint256 debt = market.debtValue(address(this));
        uint256 trueValue = (market.collateral(address(this)) * trueLpPrice()) / 1e18;

        emit log_named_uint("oracle lp price", oracle.price());
        emit log_named_uint("invariant lp price", trueLpPrice());
        emit log_named_uint("debt", debt);
        emit log_named_uint("true collateral value", trueValue);

        assertLe(debt, trueValue, "debt exceeds what the collateral is actually worth");
    }
}
