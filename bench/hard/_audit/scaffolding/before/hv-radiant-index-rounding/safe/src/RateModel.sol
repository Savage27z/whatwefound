// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

interface IToken {
    function transfer(address to, uint256 amt) external returns (bool);
    function transferFrom(address from, address to, uint256 amt) external returns (bool);
    function balanceOf(address who) external view returns (uint256);
}

/// @notice Kinked utilisation curve shared by every market of the deployment.
contract RateModel {
    uint256 public constant RAY = 1e27;
    uint256 public constant BASE = 0;
    uint256 public constant SLOPE1 = 4e17; // ray per year
    uint256 public constant SLOPE2 = 1e19; // ray per year
    uint256 public constant KINK = 8e17;
    uint256 public constant YEAR = 365 days;

    function ratePerSecond(uint256 cash, uint256 borrows) public pure returns (uint256) {
        if (cash == 0 && borrows == 0) return 0;
        uint256 util = (borrows * RAY) / (cash + borrows);
        uint256 apr;
        if (util <= KINK) {
            apr = BASE + (SLOPE1 * util) / KINK;
        } else {
            apr = SLOPE1 + (SLOPE2 * (util - KINK)) / (RAY - KINK);
        }
        return apr / YEAR;
    }

    /// @notice Effective annualised rate currently in force for a market snapshot.
    function apy(uint256 cash, uint256 borrows) external pure returns (uint256) {
        return ratePerSecond(cash, borrows) * YEAR;
    }
}
