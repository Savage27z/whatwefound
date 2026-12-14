// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

interface IFeed {
    function latestAnswer() external view returns (int256);
    function decimals() external view returns (uint8);
}

/// @notice Per-asset feed registry used by the risk layer. Answers are widened
///         to 18 decimals so every consumer works in the same unit.
contract PriceOracle {
    address public immutable admin;
    mapping(address => IFeed) public feedOf;
    mapping(address => uint256) public maxStaleness;

    constructor() {
        admin = msg.sender;
    }

    function setFeed(address asset, IFeed feed, uint256 staleness) external {
        require(msg.sender == admin, "not admin");
        feedOf[asset] = feed;
        maxStaleness[asset] = staleness;
    }

    function price(address asset) public view returns (uint256) {
        IFeed f = feedOf[asset];
        require(address(f) != address(0), "no feed");
        int256 answer = f.latestAnswer();
        require(answer > 0, "feed");
        uint8 d = f.decimals();
        if (d == 18) return uint256(answer);
        if (d < 18) return uint256(answer) * (10 ** (18 - d));
        return uint256(answer) / (10 ** (d - 18));
    }

    function valueOf(address asset, uint256 amount) external view returns (uint256) {
        return (amount * price(asset)) / 1e18;
    }
}
