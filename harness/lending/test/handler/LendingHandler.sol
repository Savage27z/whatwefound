// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import {Test} from "forge-std/Test.sol";
import {MockERC20} from "../../src/MockERC20.sol";
import {MockLendingPool} from "../../src/MockLendingPool.sol";

/// @notice Fuzz target for MockLendingPool.
///
/// Bindings (a "binding" is one function the fuzzer may call):
///   deposit / withdraw / borrow / repay / liquidate / movePrice / warp / donate
///   plus two deliberate boundary probes: withdrawBeyondAllowance, borrowBeyondLimit.
///
/// The handler maintains the system in an equilibrium a real market would also
/// reach: after any price move or time warp, everything liquidatable is liquidated
/// by a funded actor. Without that, a 50% price crash would break "sum(debt) <=
/// sum(collateral*threshold)" for reasons that are not bugs (see README).
///
/// Ghost variables (the only state the invariants trust):
///   ghostSumDebt, ghostSumCollateralValueAtCurrentPrice      - running sums
///   overAllowanceWithdraws, overLimitBorrows                 - must stay 0
///   blockedWithdraws, allowedWithdraws, liquidations, ...    - prove paths ran
contract LendingHandler is Test {
    uint256 internal constant WAD = 1e18;

    MockLendingPool public immutable pool;
    MockERC20 public immutable collateralAsset;
    MockERC20 public immutable debtAsset;

    address[] public actors;
    address internal currentActor;

    // ---- ghost accounting
    uint256 public ghostSumDebt;
    uint256 public ghostSumCollateral;
    uint256 public ghostBadDebtSeen;

    // ---- ghost call counters
    uint256 public depositCalls;
    uint256 public withdrawCalls;
    uint256 public allowedWithdraws;
    uint256 public blockedWithdraws;
    uint256 public borrowCalls;
    uint256 public repayCalls;
    uint256 public liquidationCalls;
    uint256 public priceMoves;
    uint256 public warps;

    // ---- ghost violation counters (must remain zero)
    uint256 public overAllowanceWithdraws;
    uint256 public overLimitBorrows;

    modifier useActor(uint256 actorSeed) {
        currentActor = actors[bound(actorSeed, 0, actors.length - 1)];
        vm.startPrank(currentActor);
        _;
        vm.stopPrank();
    }

    constructor(MockLendingPool _pool, address[] memory _actors) {
        pool = _pool;
        collateralAsset = pool.collateralAsset();
        debtAsset = pool.debtAsset();
        actors = _actors;
        for (uint256 i = 0; i < _actors.length; i++) {
            vm.prank(_actors[i]);
            collateralAsset.approve(address(pool), type(uint256).max);
            vm.prank(_actors[i]);
            debtAsset.approve(address(pool), type(uint256).max);
        }
    }

    function actorCount() external view returns (uint256) {
        return actors.length;
    }

    function actorAt(uint256 i) external view returns (address) {
        return actors[i];
    }

    // ------------------------------------------------------------- bindings

    function depositCollateral(uint256 actorSeed, uint256 amount) external useActor(actorSeed) {
        address actor = currentActor;
        uint256 bal = collateralAsset.balanceOf(actor);
        amount = bound(amount, 0, bal);
        (uint256 dPre, uint256 cPre) = (pool.userDebt(actor), pool.userCollateral(actor));
        try pool.supplyCollateral(amount) {
            depositCalls++;
        } catch {}
        _sync(actor, dPre, cPre);
    }

    function withdrawCollateral(uint256 actorSeed, uint256 amount) external useActor(actorSeed) {
        address actor = currentActor;
        uint256 maxW = pool.maxWithdraw(actor);
        amount = bound(amount, 0, pool.userCollateral(actor));
        (uint256 dPre, uint256 cPre) = (pool.userDebt(actor), pool.userCollateral(actor));
        try pool.withdrawCollateral(amount) {
            withdrawCalls++;
            if (amount <= maxW) allowedWithdraws++;
        } catch {
            if (amount > maxW) blockedWithdraws++;
        }
        _sync(actor, dPre, cPre);
    }

    /// @notice Attempts to withdraw `maxWithdraw + extra`. Must always be rejected.
    function withdrawBeyondAllowance(uint256 actorSeed, uint256 extra) external useActor(actorSeed) {
        address actor = currentActor;
        uint256 maxW = pool.maxWithdraw(actor);
        uint256 held = pool.userCollateral(actor);
        if (held == 0) return;
        uint256 amount = bound(maxW + bound(extra, 1, 1e24), 1, held);
        if (amount <= maxW) return;
        (uint256 dPre, uint256 cPre) = (pool.userDebt(actor), pool.userCollateral(actor));
        try pool.withdrawCollateral(amount) {
            overAllowanceWithdraws++;
        } catch {
            blockedWithdraws++;
        }
        _sync(actor, dPre, cPre);
    }

    function borrow(uint256 actorSeed, uint256 amount) external useActor(actorSeed) {
        address actor = currentActor;
        uint256 maxB = pool.maxBorrow(actor);
        amount = bound(amount, 0, maxB == 0 ? 0 : maxB);
        (uint256 dPre, uint256 cPre) = (pool.userDebt(actor), pool.userCollateral(actor));
        try pool.borrow(amount) {
            borrowCalls++;
        } catch {}
        _sync(actor, dPre, cPre);
    }

    /// @notice Attempts to borrow past the collateral factor. Must always be rejected.
    function borrowBeyondLimit(uint256 actorSeed, uint256 extra) external useActor(actorSeed) {
        address actor = currentActor;
        uint256 maxB = pool.maxBorrow(actor);
        uint256 amount = maxB + bound(extra, 1, 1e24);
        if (amount > pool.liquidity()) return;
        (uint256 dPre, uint256 cPre) = (pool.userDebt(actor), pool.userCollateral(actor));
        try pool.borrow(amount) {
            overLimitBorrows++;
        } catch {}
        _sync(actor, dPre, cPre);
    }

    function repay(uint256 actorSeed, uint256 amount) external useActor(actorSeed) {
        address actor = currentActor;
        pool.poke(actor);
        uint256 debt = pool.userDebt(actor);
        if (debt == 0) return;
        amount = bound(amount, 0, debt);
        amount = amount > debtAsset.balanceOf(actor) ? debtAsset.balanceOf(actor) : amount;
        (uint256 dPre, uint256 cPre) = (pool.userDebt(actor), pool.userCollateral(actor));
        try pool.repay(amount) {
            repayCalls++;
        } catch {}
        _sync(actor, dPre, cPre);
    }

    function liquidate(uint256 borrowerSeed, uint256 liquidatorSeed, uint256 repayAmount)
        external
        useActor(liquidatorSeed)
    {
        address borrower = actors[bound(borrowerSeed, 0, actors.length - 1)];
        (uint256 bdPre, uint256 bcPre) = (pool.userDebt(borrower), pool.userCollateral(borrower));
        pool.poke(borrower);
        if (borrower == currentActor || !pool.isLiquidatable(borrower)) {
            _sync(borrower, bdPre, bcPre);
            return;
        }
        uint256 debt = pool.userDebt(borrower);
        repayAmount = bound(repayAmount, 1, debt);
        uint256 badPre = pool.badDebt();
        try pool.liquidate(borrower, repayAmount) {
            liquidationCalls++;
            ghostBadDebtSeen += pool.badDebt() - badPre;
        } catch {}
        _sync(borrower, bdPre, bcPre);
    }

    /// @notice Drives the oracle, then restores equilibrium as a real keeper would.
    function movePrice(uint256 priceSeed) external {
        uint256 base = pool.collateralPrice();
        uint256 newPrice = bound(priceSeed, base / 10, base * 10);
        if (newPrice == 0) return;
        pool.setPrice(newPrice);
        priceMoves++;
        _enforceEquilibrium();
    }

    function warp(uint256 dt) external {
        dt = bound(dt, 1, 30 days);
        warps++;
        vm.warp(block.timestamp + dt);
        // _enforceEquilibrium pokes every actor (charging interest) and liquidates,
        // syncing the ghost sums around all of it.
        _enforceEquilibrium();
    }

    /// @notice A third party pushes tokens into the pool. Backing may only improve.
    function donate(uint256 amount) external {
        amount = bound(amount, 1, 1e24);
        collateralAsset.mint(address(pool), amount);
        debtAsset.mint(address(pool), amount);
    }

    // -------------------------------------------------------------- helpers

    function _sync(address actor, uint256 dPre, uint256 cPre) internal {
        uint256 d = pool.userDebt(actor);
        uint256 c = pool.userCollateral(actor);
        ghostSumDebt = ghostSumDebt - dPre + d;
        ghostSumCollateral = ghostSumCollateral - cPre + c;
    }

    /// @dev Liquidate every actor that is currently liquidatable, with a funded
    ///      liquidator, so the invariant is about the protocol and not about prices.
    function _enforceEquilibrium() internal {
        uint256 n = actors.length;
        uint256[] memory dPre = new uint256[](n);
        uint256[] memory cPre = new uint256[](n);
        for (uint256 i = 0; i < n; i++) {
            dPre[i] = pool.userDebt(actors[i]);
            cPre[i] = pool.userCollateral(actors[i]);
        }
        _liquidateLoop();
        for (uint256 i = 0; i < n; i++) {
            _sync(actors[i], dPre[i], cPre[i]);
        }
    }

    function _liquidateLoop() internal {
        address liquidator = actors[0];
        for (uint256 i = 0; i < actors.length; i++) {
            address borrower = actors[i];
            for (uint256 guard = 0; guard < 4; guard++) {
                pool.poke(borrower);
                if (!pool.isLiquidatable(borrower)) break;
                uint256 debt = pool.userDebt(borrower);
                uint256 badPre = pool.badDebt();
                vm.prank(liquidator);
                try pool.liquidate(borrower, debt) {
                    liquidationCalls++;
                    ghostBadDebtSeen += pool.badDebt() - badPre;
                } catch {
                    break;
                }
            }
        }
    }
}
