// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import {Test} from "forge-std/Test.sol";
import {MockERC20} from "../../src/MockERC20.sol";
import {StakingRewards} from "../../src/StakingRewards.sol";

/// @notice Fuzz target for StakingRewards.
///
/// Bindings: stake, unstake, claim, transferShares, fund (notifyRewardAmount),
/// warp (advance time), flashStake (stake + claim in the same block on a clean
/// account: must pay nothing).
///
/// Ghost variables - an independent reference implementation of the reward curve:
///   ghostRpt[a], ghostAccrued[a]  - per-actor integral of balance * d(rewardPerToken)
///   ghostClaimed[a]              - per-actor rewards actually received
///   ghostFunded                  - rewards ever funded
///   flashRewards                 - rewards a same-block stake+claim captured (must be 0)
contract StakingHandler is Test {
    uint256 internal constant PRECISION = 1e18;

    StakingRewards public immutable staking;
    MockERC20 public immutable stakeToken;
    MockERC20 public immutable rewardToken;

    address[] public actors;
    address public immutable funder;

    mapping(address => uint256) public ghostRpt;
    mapping(address => uint256) public ghostAccrued;
    mapping(address => uint256) public ghostClaimed;

    uint256 public ghostFunded;
    uint256 public flashRewards;
    uint256 public flashProbes;

    uint256 public stakeCalls;
    uint256 public unstakeCalls;
    uint256 public claimCalls;
    uint256 public transferCalls;
    uint256 public fundingRounds;
    uint256 public warps;
    uint256 public rejectedCalls;

    constructor(StakingRewards _staking, address[] memory _actors, address _funder) {
        staking = _staking;
        stakeToken = staking.stakeToken();
        rewardToken = staking.rewardToken();
        actors = _actors;
        funder = _funder;
        for (uint256 i = 0; i < _actors.length; i++) {
            vm.prank(_actors[i]);
            stakeToken.approve(address(staking), type(uint256).max);
        }
        vm.prank(_funder);
        rewardToken.approve(address(staking), type(uint256).max);
        _tick();
    }

    function actorCount() external view returns (uint256) {
        return actors.length;
    }

    function actorAt(uint256 i) external view returns (address) {
        return actors[i];
    }

    // ------------------------------------------------------------- bindings

    function stake(uint256 actorSeed, uint256 amount) external {
        address a = actors[bound(actorSeed, 0, actors.length - 1)];
        amount = bound(amount, 1, stakeToken.balanceOf(a));
        _tick();
        vm.startPrank(a);
        try staking.stake(amount) {
            stakeCalls++;
        } catch {
            rejectedCalls++;
        }
        vm.stopPrank();
        _tick();
    }

    function unstake(uint256 actorSeed, uint256 amount) external {
        address a = actors[bound(actorSeed, 0, actors.length - 1)];
        uint256 bal = staking.balanceOf(a);
        if (bal == 0) return;
        amount = bound(amount, 1, bal);
        _tick();
        vm.startPrank(a);
        try staking.withdraw(amount) {
            unstakeCalls++;
        } catch {
            rejectedCalls++;
        }
        vm.stopPrank();
        _tick();
    }

    function claim(uint256 actorSeed) external {
        address a = actors[bound(actorSeed, 0, actors.length - 1)];
        _tick();
        uint256 before = rewardToken.balanceOf(a);
        vm.prank(a);
        try staking.getReward() {
            uint256 paid = rewardToken.balanceOf(a) - before;
            ghostClaimed[a] += paid;
            if (paid > 0) claimCalls++;
        } catch {
            rejectedCalls++;
        }
        _tick();
    }

    function transferShares(uint256 fromSeed, uint256 toSeed, uint256 amount) external {
        address from = actors[bound(fromSeed, 0, actors.length - 1)];
        address to = actors[bound(toSeed, 0, actors.length - 1)];
        uint256 bal = staking.balanceOf(from);
        if (bal == 0 || from == to) return;
        amount = bound(amount, 1, bal);
        _tick();
        vm.startPrank(from);
        try staking.transfer(to, amount) {
            transferCalls++;
        } catch {
            rejectedCalls++;
        }
        vm.stopPrank();
        _tick();
    }

    function fund(uint256 amount) external {
        amount = bound(amount, 1e18, 1e24);
        rewardToken.mint(funder, amount);
        _tick();
        vm.prank(funder);
        try staking.notifyRewardAmount(amount) {
            ghostFunded += amount;
            fundingRounds++;
        } catch {
            rejectedCalls++;
        }
        _tick();
    }

    function warp(uint256 dt) external {
        dt = bound(dt, 1, 10 days);
        warps++;
        vm.warp(block.timestamp + dt);
        _tick();
    }

    /// @notice Stake and claim in one block on an account with no position and no
    ///         pending rewards. Flash-stake inflation would show up as a reward here.
    function flashStake(uint256 actorSeed, uint256 amount) external {
        address a = actors[bound(actorSeed, 0, actors.length - 1)];
        if (staking.balanceOf(a) != 0 || staking.earned(a) != 0 || staking.rewards(a) != 0) return;
        amount = bound(amount, 1e12, stakeToken.balanceOf(a));
        _tick();
        uint256 before = rewardToken.balanceOf(a);
        vm.startPrank(a);
        try staking.stake(amount) {
            staking.getReward();
        } catch {
            vm.stopPrank();
            rejectedCalls++;
            return;
        }
        vm.stopPrank();
        uint256 paid = rewardToken.balanceOf(a) - before;
        flashProbes++;
        if (paid > 1) {
            flashRewards += paid;
            ghostClaimed[a] += paid;
        }
        _tick();
    }

    // --------------------------------------------------------------- ghosting

    function _tick() internal {
        uint256 rpt = staking.rewardPerToken();
        for (uint256 i = 0; i < actors.length; i++) {
            address a = actors[i];
            uint256 prev = ghostRpt[a];
            if (rpt > prev) {
                ghostAccrued[a] += (staking.balanceOf(a) * (rpt - prev)) / PRECISION;
                ghostRpt[a] = rpt;
            }
        }
    }
}
