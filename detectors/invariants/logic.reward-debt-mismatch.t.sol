// SPDX-License-Identifier: MIT
pragma solidity ^0.8.20;

import {Test} from "forge-std/Test.sol";

contract MockToken {
    mapping(address => uint256) public balanceOf;
    function mint(address to, uint256 a) external { balanceOf[to] += a; }
    function transfer(address to, uint256 a) external returns (bool) {
        balanceOf[msg.sender] -= a; balanceOf[to] += a; return true;
    }
    function transferFromMock(address from, address to, uint256 a) external {
        balanceOf[from] -= a; balanceOf[to] += a;
    }
}

/// MasterChef-shaped staking with a missing reward update on `withdraw` and a debt order bug.
contract FarmStub {
    MockToken public staking;
    MockToken public reward;
    uint256 public accPerShare;          // 1e18-scaled
    uint256 public totalStaked;
    uint256 public constant RATE = 1e18; // 1 reward per staked token per update

    mapping(address => uint256) public stakeOf;
    mapping(address => uint256) public debt;   // stake * accPerShare / 1e18
    mapping(address => uint256) public accrued;

    constructor(MockToken s, MockToken r) { staking = s; reward = r; }

    function _updatePool() internal {
        if (totalStaked > 0) accPerShare += (RATE * 1e18) / totalStaked;
    }

    function stake(uint256 amt) external {
        _updatePool();
        staking.transferFromMock(msg.sender, address(this), amt);
        accrued[msg.sender] += (amt * accPerShare) / 1e18 - debt[msg.sender];
        stakeOf[msg.sender] += amt;
        totalStaked += amt;
        debt[msg.sender] = (stakeOf[msg.sender] * accPerShare) / 1e18;
    }

    // BUG SHAPE: no _updatePool() here, and debt is recomputed from the OLD stake.
    function withdraw(uint256 amt) external {
        accrued[msg.sender] += (stakeOf[msg.sender] * accPerShare) / 1e18 - debt[msg.sender];
        stakeOf[msg.sender] -= amt;
        totalStaked -= amt;
        staking.transfer(msg.sender, amt);
    }

    function claim() external returns (uint256 amt) {
        amt = accrued[msg.sender];
        accrued[msg.sender] = 0;
        debt[msg.sender] = (stakeOf[msg.sender] * accPerShare) / 1e18;
        reward.transfer(msg.sender, amt);
    }
}

contract RewardHandler is Test {
    FarmStub public farm;
    MockToken public staking;
    MockToken public reward;

    constructor(FarmStub f, MockToken s, MockToken r) { farm = f; staking = s; reward = r; }

    function stake(uint256 amt) public {
        amt = bound(amt, 1, 1e21);
        staking.mint(address(this), amt);
        farm.stake(amt);
    }

    function withdraw(uint256 amt) public {
        amt = bound(amt, 1, farm.stakeOf(address(this)));
        farm.withdraw(amt);
    }

    function claim() public { farm.claim(); }
}

contract RewardDebtInvariantTest is Test {
    FarmStub farm;
    MockToken staking;
    MockToken reward;
    RewardHandler handler;

    function setUp() public {
        staking = new MockToken();
        reward = new MockToken();
        farm = new FarmStub(staking, reward);
        reward.mint(address(farm), 1e30);
        handler = new RewardHandler(farm, staking, reward);
        targetContract(address(handler));
    }

    /// The farm must never promise more rewards than it was funded with.
    function invariant_rewards_fully_backed() public view {
        assertLe(farm.accrued(address(handler)), reward.balanceOf(address(farm)), "unbacked reward accrual");
    }

    /// Debt must always match the live position.
    function invariant_debt_matches_position() public view {
        uint256 expected = (farm.stakeOf(address(handler)) * farm.accPerShare()) / 1e18;
        assertLe(farm.debt(address(handler)), expected + 1, "reward debt ahead of position");
    }
}
