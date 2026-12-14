// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import "forge-std/Test.sol";
import {Token, IToken} from "../src/Token.sol";
import {StablePool} from "../src/StablePool.sol";
import {BPTOracle} from "../src/BPTOracle.sol";
import {Market} from "../src/Market.sol";

/// @notice Runs an enter/exit cycle with a borrowing call from the ETH leg, as
///         an integrator contract would, and checks that the position stays
///         covered by its collateral.
contract Hard is Test {
    Token ethToken;
    Token stable;
    StablePool pool;
    BPTOracle oracle;
    Market market;

    address provider = address(0xBEEF);

    uint256 constant POOL_ETH = 1_000e18;
    uint256 constant POOL_TOKEN = 1_000e18;
    uint256 constant SEED_ETH = 100e18;
    uint256 constant SEED_TOKEN = 100e18;
    uint256 constant CYCLE_ETH = 9_000e18;
    uint256 constant CYCLE_TOKEN = 9_000e18;

    bool private armed;

    receive() external payable {
        if (armed) {
            armed = false;
            uint256 cap = market.borrowCapacity(address(this));
            if (cap > 0) market.borrow(cap);
        }
    }

    function setUp() public {
        ethToken = new Token("Wrapped Ether", "WETH", 18);
        stable = new Token("USD Stable", "USDS", 18);
        pool = new StablePool(IToken(address(ethToken)));
        oracle = new BPTOracle(pool);
        market = new Market(IToken(address(stable)), pool, oracle);

        vm.deal(provider, POOL_ETH);
        ethToken.mint(provider, POOL_TOKEN);
        vm.startPrank(provider);
        ethToken.approve(address(pool), type(uint256).max);
        pool.join{value: POOL_ETH}(POOL_TOKEN);
        vm.stopPrank();

        stable.mint(provider, 2_000e18);
        vm.startPrank(provider);
        stable.approve(address(market), type(uint256).max);
        market.supply(2_000e18);
        vm.stopPrank();

        vm.deal(address(this), SEED_ETH + CYCLE_ETH);
        ethToken.mint(address(this), SEED_TOKEN + CYCLE_TOKEN);
        ethToken.approve(address(pool), type(uint256).max);
        pool.approve(address(market), type(uint256).max);

        uint256 seedLp = pool.join{value: SEED_ETH}(SEED_TOKEN);
        market.depositCollateral(seedLp);

        stable.mint(address(this), 0);
    }

    function test_PositionStaysCoveredAcrossExit() public {
        uint256 lp = pool.join{value: CYCLE_ETH}(CYCLE_TOKEN);
        armed = true;
        pool.exit(lp);

        emit log_named_uint("rate", pool.getRate());
        emit log_named_uint("debt", market.debtValue(address(this)));
        emit log_named_uint("collateral value", market.collateralValue(address(this)));

        assertLe(
            market.debtValue(address(this)),
            market.collateralValue(address(this)),
            "debt exceeds collateral after an exit"
        );
    }
}
