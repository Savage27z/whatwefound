// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import "forge-std/Test.sol";
import {Token, IToken} from "../src/Token.sol";
import {StablePool} from "../src/StablePool.sol";
import {BPTOracle} from "../src/BPTOracle.sol";
import {Market} from "../src/Market.sol";

/// @notice Re-runs the exit-window borrow against the hardened pool and probes
///         the other ways to move the quote the market marks collateral at.
contract Attack is Test {
    Token ethToken;
    Token stable;
    StablePool pool;
    BPTOracle oracle;
    Market market;

    address provider = address(0xBEEF);

    uint256 constant POOL_ETH = 1_000e18;
    uint256 constant POOL_TOKEN = 1_000e18;

    uint256 private armed;
    uint256 private borrowRound;

    receive() external payable {
        if (armed > 0) {
            armed -= 1;
            uint256 cap = market.borrowCapacity(address(this));
            if (cap > 0) market.borrow(cap);
            if (borrowRound > 0) {
                borrowRound -= 1;
                // try to unwind the remaining collateral inside the window
                uint256 lp = pool.balanceOf(address(this));
                if (lp > 0) try pool.exit(lp) {} catch {}
            }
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

        vm.deal(address(this), 20_000e18);
        ethToken.mint(address(this), 20_000e18);
        ethToken.approve(address(pool), type(uint256).max);
        pool.approve(address(market), type(uint256).max);
    }

    /// The published read-only-reentrancy path: borrow from the ETH leg of an
    /// exit. The reserves are written before the payout in the hardened pool, so
    /// the quote the borrow is sized against is already post-exit.
    function test_D1_BorrowInsideExitWindowIsSizedAtPostExitRate() public {
        uint256 seedLp = pool.join{value: 100e18}(100e18);
        market.depositCollateral(seedLp);

        uint256 lp = pool.join{value: 9_000e18}(9_000e18);
        armed = 1;
        pool.exit(lp);

        emit log_named_uint("rate now", pool.getRate());
        emit log_named_uint("debt", market.debtValue(address(this)));
        emit log_named_uint("collateral value", market.collateralValue(address(this)));
        assertLe(market.debtValue(address(this)), market.collateralValue(address(this)), "borrow below collateral value");
    }

    /// Direct ETH donation is not counted in the tracked reserves, so it cannot
    /// inflate the mark.
    function test_D2_DirectDonationDoesNotMoveTheQuote() public {
        uint256 seedLp = pool.join{value: 100e18}(100e18);
        market.depositCollateral(seedLp);
        uint256 rateBefore = pool.getRate();
        uint256 capBefore = market.borrowCapacity(address(this));

        vm.deal(address(this), 10_000e18);
        (bool sent,) = address(pool).call{value: 5_000e18}("");
        require(sent, "donation");

        uint256 rateAfter = pool.getRate();
        uint256 capAfter = market.borrowCapacity(address(this));
        emit log_named_uint("rate before", rateBefore);
        emit log_named_uint("rate after", rateAfter);
        emit log_named_uint("capacity before", capBefore);
        emit log_named_uint("capacity after", capAfter);
        assertEq(rateAfter, rateBefore, "donation moved the quote");
        assertEq(capAfter, capBefore, "donation moved the borrow limit");
    }

    /// A wildly imbalanced join mints almost no LP, so any quote gain it buys
    /// costs more than the extra borrowing it unlocks.
    function test_D3_ImbalancedJoinIsNotProfitable() public {
        uint256 startEth = address(this).balance;
        uint256 startTok = ethToken.balanceOf(address(this));
        int256 startStable = int256(stable.balanceOf(address(this)));

        uint256 lp = pool.join{value: 10_000e18}(1);
        market.depositCollateral(lp);
        uint256 cap = market.borrowCapacity(address(this));
        uint256 cash = stable.balanceOf(address(market));
        if (cap > cash) cap = cash;
        emit log_named_uint("lp minted", lp);
        emit log_named_uint("borrow capacity", cap);
        if (cap > 0) market.borrow(cap);

        int256 stableGain = int256(stable.balanceOf(address(this))) - startStable;
        int256 spent = int256(startEth - address(this).balance) + int256(startTok - ethToken.balanceOf(address(this)));
        emit log_named_int("stable gained", stableGain);
        emit log_named_int("capital spent", spent);
        assertLe(stableGain, spent, "imbalanced join paid for itself");
    }

    /// Exit inside the borrow window must not be able to unbundle the collateral
    /// twice.
    function test_D4_NoDoubleUnwindInsideWindow() public {
        uint256 seedLp = pool.join{value: 100e18}(100e18);
        market.depositCollateral(seedLp);
        uint256 lp = pool.join{value: 9_000e18}(9_000e18);

        armed = 1;
        borrowRound = 1;
        pool.exit(lp);

        emit log_named_uint("lp left", pool.balanceOf(address(this)));
        emit log_named_uint("debt", market.debtValue(address(this)));
        emit log_named_uint("pool eth", address(pool).balance);
        // the market still holds the collateral, which must cover the debt
        assertLe(market.debtValue(address(this)), market.collateralValue(address(this)), "collateral unbundled");
    }

    /// A supplier cannot pull more than it put in, even while the market's cash
    /// is partly lent out.
    function test_D6_SupplierCannotWithdrawMoreThanSupplied() public {
        stable.mint(address(this), 1_000e18);
        stable.approve(address(market), type(uint256).max);
        market.supply(1_000e18);
        (bool ok,) = address(market).call(abi.encodeCall(Market.withdrawSupply, (3_000e18)));
        assertFalse(ok, "supplier withdrew more than it supplied");
        market.withdrawSupply(1_000e18);
        assertEq(stable.balanceOf(address(this)), 1_000e18, "supply not returned");
    }

    /// Plain cycle: join then exit at par, value conserved.
    function test_D5_RoundTripIsNeutral() public {
        uint256 startEth = address(this).balance;
        uint256 startTok = ethToken.balanceOf(address(this));
        uint256 lp = pool.join{value: 1_000e18}(1_000e18);
        pool.exit(lp);
        uint256 endEth = address(this).balance;
        uint256 endTok = ethToken.balanceOf(address(this));
        assertEq(endEth, startEth, "eth not returned");
        assertEq(endTok, startTok, "token not returned");
    }
}
