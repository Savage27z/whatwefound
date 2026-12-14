// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

interface IERC20 {
    function transfer(address to, uint256 amt) external returns (bool);
    function transferFrom(address from, address to, uint256 amt) external returns (bool);
    function approve(address spender, uint256 amt) external returns (bool);
    function balanceOf(address who) external view returns (uint256);
}

interface Aggregator {
    function latestRoundData() external view returns (uint80, int256, uint256, uint256, uint80);
    function decimals() external view returns (uint8);
}

contract Protocol {
    Aggregator public feed;
    IERC20 public collateral;
    IERC20 public asset;
    mapping(address => uint256) public colValue;
    mapping(address => uint256) public debt;

    constructor(address _feed, address _c, address _a) {
        feed = Aggregator(_feed);
        collateral = IERC20(_c);
        asset = IERC20(_a);
    }

    uint256 public constant MAX_STALENESS = 1 hours;

    function price() public view returns (uint256) {
        (, int256 ans, , uint256 updatedAt, ) = feed.latestRoundData();
        require(ans > 0, "invalid answer");
        require(updatedAt != 0 && block.timestamp - updatedAt <= MAX_STALENESS, "stale answer");
        uint8 d = feed.decimals();
        if (d < 18) return uint256(ans) * (10 ** (18 - d));
        return uint256(ans) / (10 ** (d - 18));
    }

    function deposit(uint256 amt) external {
        collateral.transferFrom(msg.sender, address(this), amt);
        colValue[msg.sender] += (amt * price()) / 1e18;
    }

    function borrow(uint256 amt) external {
        require(debt[msg.sender] + amt <= (colValue[msg.sender] * 70) / 100, "undercollateralized");
        debt[msg.sender] += amt;
        asset.transfer(msg.sender, amt);
    }
}
