// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import {MockERC20} from "./MockERC20.sol";

/// @notice Synthetix-style reward-per-share staking with *transferable* stake
///         shares. Making the position transferable is what forces the reward
///         bookkeeping to be correct on `transfer` as well as on stake/unstake;
///         forgetting `updateReward` in the transfer path is a classic bug.
///
/// Accounting model:
///   earned(a)  = balanceOf(a) * (rewardPerToken() - userRewardPerTokenPaid[a]) / 1e18 + rewards[a]
///   totalFunded - totalClaimed == rewardToken.balanceOf(this)      (exact)
///   sum over users of (claimed + earned) <= totalFunded            (no reward printing)
contract StakingRewards {
    uint256 public constant PRECISION = 1e18;

    MockERC20 public immutable stakeToken;
    MockERC20 public immutable rewardToken;

    uint256 public duration = 7 days;
    uint256 public rewardRate; // reward tokens per second
    uint256 public periodFinish;
    uint256 public lastUpdateTime;
    uint256 public rewardPerTokenStored;

    uint256 public totalSupply;
    mapping(address => uint256) public balanceOf;
    mapping(address => mapping(address => uint256)) public allowance;

    mapping(address => uint256) public userRewardPerTokenPaid;
    mapping(address => uint256) public rewards;

    uint256 public totalFunded;
    uint256 public totalClaimed;

    event Staked(address indexed user, uint256 amount);
    event Withdrawn(address indexed user, uint256 amount);
    event RewardPaid(address indexed user, uint256 amount);
    event RewardAdded(uint256 amount, uint256 periodFinish);
    event Transfer(address indexed from, address indexed to, uint256 value);

    error ZeroAmount();
    error InsufficientBalance();
    error InsufficientAllowance();

    constructor(MockERC20 _stakeToken, MockERC20 _rewardToken) {
        stakeToken = _stakeToken;
        rewardToken = _rewardToken;
    }

    // ------------------------------------------------------------------ views

    function lastTimeRewardApplicable() public view returns (uint256) {
        return block.timestamp < periodFinish ? block.timestamp : periodFinish;
    }

    function rewardPerToken() public view returns (uint256) {
        if (totalSupply == 0) return rewardPerTokenStored;
        return rewardPerTokenStored
            + ((lastTimeRewardApplicable() - lastUpdateTime) * rewardRate * PRECISION) / totalSupply;
    }

    function earned(address account) public view returns (uint256) {
        return (balanceOf[account] * (rewardPerToken() - userRewardPerTokenPaid[account])) / PRECISION
            + rewards[account];
    }

    // -------------------------------------------------------------- mutations

    modifier updateReward(address account) {
        rewardPerTokenStored = rewardPerToken();
        lastUpdateTime = lastTimeRewardApplicable();
        if (account != address(0)) {
            rewards[account] = earned(account);
            userRewardPerTokenPaid[account] = rewardPerTokenStored;
        }
        _;
    }

    function stake(uint256 amount) external updateReward(msg.sender) {
        if (amount == 0) revert ZeroAmount();
        stakeToken.transferFrom(msg.sender, address(this), amount);
        totalSupply += amount;
        balanceOf[msg.sender] += amount;
        emit Staked(msg.sender, amount);
    }

    function withdraw(uint256 amount) external updateReward(msg.sender) {
        if (amount == 0) revert ZeroAmount();
        if (amount > balanceOf[msg.sender]) revert InsufficientBalance();
        totalSupply -= amount;
        balanceOf[msg.sender] -= amount;
        stakeToken.transfer(msg.sender, amount);
        emit Withdrawn(msg.sender, amount);
    }

    function getReward() external updateReward(msg.sender) {
        uint256 reward = rewards[msg.sender];
        if (reward == 0) return;
        rewards[msg.sender] = 0;
        totalClaimed += reward;
        rewardToken.transfer(msg.sender, reward);
        emit RewardPaid(msg.sender, reward);
    }

    /// @notice Funds `amount` of rewards over the next `duration`. Any unspent
    ///         tail from the previous period is intentionally dropped, which keeps
    ///         `totalFunded - totalClaimed == balance` exact.
    function notifyRewardAmount(uint256 amount) external updateReward(address(0)) {
        if (amount == 0) revert ZeroAmount();
        rewardToken.transferFrom(msg.sender, address(this), amount);
        totalFunded += amount;
        rewardRate = amount / duration;
        lastUpdateTime = block.timestamp;
        periodFinish = block.timestamp + duration;
        emit RewardAdded(amount, periodFinish);
    }

    function approve(address spender, uint256 amount) external returns (bool) {
        allowance[msg.sender][spender] = amount;
        return true;
    }

    /// @dev Shares are transferable, so both ends of the transfer must settle their
    ///      reward debt before balances move.
    function transfer(address to, uint256 amount) external updateReward(msg.sender) updateReward(to) returns (bool) {
        if (to == address(0)) revert ZeroAmount();
        if (amount > balanceOf[msg.sender]) revert InsufficientBalance();
        balanceOf[msg.sender] -= amount;
        balanceOf[to] += amount;
        emit Transfer(msg.sender, to, amount);
        return true;
    }

    function transferFrom(address from, address to, uint256 amount)
        external
        updateReward(from)
        updateReward(to)
        returns (bool)
    {
        uint256 allowed = allowance[from][msg.sender];
        if (allowed != type(uint256).max) {
            if (allowed < amount) revert InsufficientAllowance();
            allowance[from][msg.sender] = allowed - amount;
        }
        if (amount > balanceOf[from]) revert InsufficientBalance();
        balanceOf[from] -= amount;
        balanceOf[to] += amount;
        emit Transfer(from, to, amount);
        return true;
    }
}
