// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import {Test} from "forge-std/Test.sol";
import {MockERC4626} from "../../src/MockERC4626.sol";
import {FeeOnTransferERC20} from "../../src/FeeOnTransferERC20.sol";

/// @notice Fuzz target for MockERC4626.
///
/// Bindings: deposit, mint, withdraw, redeem, transferShares, donate (bounded
/// yield), simulateLoss (declared loss), setTokenFee (turns the fee-on-transfer
/// behaviour on and off mid-run so the vault's "credit what arrived" logic is
/// exercised in both modes).
///
/// Ghost variables:
///   ghostPpsHighWater       - ratchet of the highest pps ever observed
///   ghostLossBudget         - pps drop the run has declared through simulateLoss
///   ghostPpsFloor/Ceil      - the band the *next* action is allowed to end in
///   ghostDeposited/ghostWithdrawn per actor - value in/out (for the round-trip test)
contract VaultHandler is Test {
    uint256 internal constant WAD = 1e18;

    MockERC4626 public immutable vault;
    FeeOnTransferERC20 public immutable asset;

    address[] public actors;
    address public immutable yieldSource;
    address internal currentActor;

    // ---- ghost accounting
    uint256 public ghostPpsHighWater;
    uint256 public ghostLossBudget;
    uint256 public ghostPpsFloor;
    uint256 public ghostPpsCeil;

    // ---- ghost call counters
    uint256 public depositCalls;
    uint256 public mintCalls;
    uint256 public withdrawCalls;
    uint256 public redeemCalls;
    uint256 public shareTransfers;
    uint256 public donations;
    uint256 public losses;
    uint256 public feeToggles;

    // ---- ghost reverts / rejections
    uint256 public rejectedCalls;

    modifier useActor(uint256 actorSeed) {
        currentActor = actors[bound(actorSeed, 0, actors.length - 1)];
        vm.startPrank(currentActor);
        _;
        vm.stopPrank();
    }

    constructor(MockERC4626 _vault, address[] memory _actors, address _yieldSource) {
        vault = _vault;
        asset = FeeOnTransferERC20(address(vault.asset()));
        actors = _actors;
        yieldSource = _yieldSource;
        for (uint256 i = 0; i < _actors.length; i++) {
            vm.prank(_actors[i]);
            asset.approve(address(vault), type(uint256).max);
        }
        vm.prank(_yieldSource);
        asset.approve(address(vault), type(uint256).max);
        ghostPpsHighWater = sharePrice();
        ghostPpsFloor = 0;
        ghostPpsCeil = type(uint256).max;
    }

    function actorCount() external view returns (uint256) {
        return actors.length;
    }

    function actorAt(uint256 i) external view returns (address) {
        return actors[i];
    }

    function sharePrice() public view returns (uint256) {
        uint256 supply = vault.totalSupply();
        if (supply == 0) return WAD;
        return (vault.totalAssets() * WAD) / supply;
    }

    // ------------------------------------------------------------- bindings

    function deposit(uint256 actorSeed, uint256 amount) external useActor(actorSeed) {
        address actor = currentActor;
        uint256 bal = asset.balanceOf(actor);
        // One in seven calls is dust-sized on purpose: rounding lives down here.
        if (amount % 7 == 0) {
            uint256 cap = vault.totalAssets() / 1_000 + 1e6;
            amount = bound(amount, 1, cap);
        } else {
            amount = bound(amount, 1, bal);
        }
        if (amount > bal) amount = bal;
        _openBandBps(5, 5);
        try vault.deposit(amount, actor) {
            depositCalls++;
        } catch {
            rejectedCalls++;
        }
        _closeBand();
    }

    function mint(uint256 actorSeed, uint256 shares) external useActor(actorSeed) {
        address actor = currentActor;
        shares = bound(shares, 1, 1e24);
        _openBandBps(5, 5);
        try vault.mint(shares, actor) {
            mintCalls++;
        } catch {
            rejectedCalls++;
        }
        _closeBand();
    }

    function withdraw(uint256 actorSeed, uint256 assets) external useActor(actorSeed) {
        address actor = currentActor;
        uint256 maxW = vault.maxWithdraw(actor);
        if (maxW == 0) return;
        assets = bound(assets, 1, maxW);
        _openBandBps(5, 5);
        try vault.withdraw(assets, actor, actor) {
            withdrawCalls++;
        } catch {
            rejectedCalls++;
        }
        _closeBand();
    }

    function redeem(uint256 actorSeed, uint256 shares) external useActor(actorSeed) {
        address actor = currentActor;
        uint256 maxR = vault.maxRedeem(actor);
        if (maxR == 0) return;
        shares = bound(shares, 1, maxR);
        _openBandBps(5, 5);
        try vault.redeem(shares, actor, actor) {
            redeemCalls++;
        } catch {
            rejectedCalls++;
        }
        _closeBand();
    }

    function transferShares(uint256 fromSeed, uint256 toSeed, uint256 shares) external useActor(fromSeed) {
        address to = actors[bound(toSeed, 0, actors.length - 1)];
        uint256 bal = vault.balanceOf(currentActor);
        shares = bound(shares, 0, bal);
        _openBandBps(5, 5);
        try vault.transfer(to, shares) {
            shareTransfers++;
        } catch {
            rejectedCalls++;
        }
        _closeBand();
    }

    /// @notice Yield arrives from outside the actor set, capped at 20% of TVL.
    ///         Unbounded third-party donations are what turn the inflation attack
    ///         on; the cap is the declared assumption of this harness (README).
    function donate(uint256 amount) external {
        uint256 tvl = vault.totalAssets();
        uint256 cap = tvl / 5;
        if (cap == 0) cap = 1;
        amount = bound(amount, 1, cap);
        asset.mint(yieldSource, amount);
        vm.prank(yieldSource);
        asset.transfer(address(vault), amount);
        donations++;
        _openBandBps(tvl == 0 ? 10_000 : (amount * 10_000) / tvl + 10, 5);
        _closeBand();
    }

    function simulateLoss(uint256 amount) external {
        uint256 tvl = vault.totalAssets();
        if (tvl == 0) return;
        amount = bound(amount, 1, tvl / 4 == 0 ? 1 : tvl / 4);
        uint256 supply = vault.totalSupply();
        _openBandBps(5, (amount * 10_000) / tvl + 10);
        vault.simulateLoss(amount);
        losses++;
        if (supply > 0) ghostLossBudget += (amount * WAD + supply - 1) / supply + 4;
        _closeBand();
    }

    function setTokenFee(uint256 bps) external {
        bps = bound(bps, 0, 500);
        asset.setFeeBps(bps);
        feeToggles++;
        _openBandBps(5, 5);
        _closeBand();
    }

    // --------------------------------------------------------------- ghosting

    /// @dev The band is a *relative* budget in basis points of the pre-call share
    ///      price, plus a few wei of per-share rounding slack so integer division
    ///      never trips it. Each binding declares the bps its own action can move.
    function _openBandBps(uint256 bpsUp, uint256 bpsDown) internal {
        uint256 supply = vault.totalSupply();
        if (supply == 0) {
            ghostPpsFloor = 0;
            ghostPpsCeil = type(uint256).max;
            return;
        }
        uint256 pps = sharePrice();
        uint256 slack = (4 * WAD) / supply + 8;
        ghostPpsCeil = pps + (pps * bpsUp) / 10_000 + slack;
        uint256 drop = (pps * bpsDown) / 10_000 + slack;
        ghostPpsFloor = pps > drop ? pps - drop : 0;
    }

    function _closeBand() internal {
        uint256 pps = sharePrice();
        if (pps > ghostPpsHighWater) ghostPpsHighWater = pps;
    }
}
