// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

interface IMarketView {
    function price() external view returns (uint256);
    function collateralOf(address who) external view returns (uint256);
    function debtOf(address who) external view returns (uint256);
}

/// @notice Converts a position into a health score and a liquidation discount.
///         The discount widens as a position deteriorates, so liquidators are
///         paid more the deeper a position is underwater.
contract RiskEngine {
    uint256 public constant LTV = 9e17;
    uint256 public constant HEALTH = 1e18;
    uint256 public constant BASE_BONUS = 2e16;
    uint256 public constant BONUS_SLOPE = 4e18;
    uint256 public constant MAX_BONUS = 2e17;

    function riskAdjusted(uint256 collateral, uint256 price) public pure returns (uint256) {
        return (((collateral * price) / 1e18) * LTV) / 1e18;
    }

    function health(address who, IMarketView market) public view returns (uint256) {
        uint256 debt = market.debtOf(who);
        if (debt == 0) return type(uint256).max;
        uint256 adj = riskAdjusted(market.collateralOf(who), market.price());
        return (adj * HEALTH) / debt;
    }

    function liquidationBonus(address who, IMarketView market) public view returns (uint256) {
        uint256 h = health(who, market);
        if (h >= HEALTH) return 0;
        uint256 bonus = BASE_BONUS + ((HEALTH - h) * BONUS_SLOPE) / 1e18;
        return bonus > MAX_BONUS ? MAX_BONUS : bonus;
    }
}
