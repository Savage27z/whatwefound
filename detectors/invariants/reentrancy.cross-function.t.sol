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

/// Staking pool: `stake` is guarded, `emergencyWithdraw` is not and pays from `totalStaked`.
contract StakeStub {
    MockToken public token;
    uint256 public totalStaked;
    mapping(address => uint256) public staked;
    bool internal _locked;

    modifier nonReentrant() { require(!_locked, "reentrant"); _locked = true; _; _locked = false; }

    constructor(MockToken t) { token = t; }

    function stake(uint256 amt) external nonReentrant {
        token.transferFromMock(msg.sender, address(this), amt);
        staked[msg.sender] += amt;
        totalStaked += amt;
    }

    // BUG SHAPE: no nonReentrant; pays from the aggregate and only then settles
    function emergencyWithdraw() external {
        uint256 amt = staked[msg.sender];
        token.transfer(msg.sender, amt);
        staked[msg.sender] = 0;
        totalStaked -= amt;
    }

    function harvest() external nonReentrant {
        // pays a proportional reward out of the same token pool
        uint256 reward = (staked[msg.sender] * 1e18) / (totalStaked == 0 ? 1 : totalStaked);
        token.transfer(msg.sender, reward);
    }
}

contract CrossFnHandler is Test {
    StakeStub public pool;
    MockToken public token;

    constructor(StakeStub p, MockToken t) { pool = p; token = t; }

    function stake(uint256 amt) public {
        amt = bound(amt, 1, 1e21);
        token.mint(address(this), amt);
        pool.stake(amt);
    }

    function emergencyWithdraw() public { try pool.emergencyWithdraw() {} catch {} }
    function harvest() public { try pool.harvest() {} catch {} }
}

contract CrossFunctionInvariantTest is Test {
    StakeStub pool;
    MockToken token;
    CrossFnHandler handler;

    function setUp() public {
        token = new MockToken();
        pool = new StakeStub(token);
        handler = new CrossFnHandler(pool, token);
        targetContract(address(handler));
    }

    /// Principal accounting must always be covered by the tokens held.
    function invariant_total_staked_backed() public view {
        assertLe(pool.totalStaked(), token.balanceOf(address(pool)), "principal paid out twice");
    }
}
