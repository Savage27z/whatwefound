// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import {IToken} from "./Token.sol";
import {HToken} from "./HToken.sol";

interface IOracle {
    function price(address asset) external view returns (uint256);
}

/// @notice Market registry and liquidity check. Collateral is counted at the
///         exchange rate reported by each hToken, weighted by its factor.
contract Comptroller {
    uint256 public constant FACTOR_SCALE = 1e18;

    IOracle public immutable oracle;
    address public immutable admin;
    address[] public markets;

    mapping(address => bool) public isMarket;
    mapping(address => uint256) public collateralFactor;

    constructor(IOracle _oracle) {
        oracle = _oracle;
        admin = msg.sender;
    }

    function listMarket(address market, uint256 factor) external {
        require(msg.sender == admin, "not admin");
        require(factor <= FACTOR_SCALE, "factor");
        if (!isMarket[market]) markets.push(market);
        isMarket[market] = true;
        collateralFactor[market] = factor;
    }

    function marketCount() external view returns (uint256) {
        return markets.length;
    }

    function collateralValue(address who) public view returns (uint256 value) {
        for (uint256 i = 0; i < markets.length; i++) {
            HToken m = HToken(markets[i]);
            uint256 tokens = m.balanceOf(who);
            if (tokens == 0) continue;
            uint256 under = (tokens * m.exchangeRateStored()) / m.RATE_SCALE();
            value += (((under * oracle.price(address(m.underlying()))) / 1e18) *
                collateralFactor[markets[i]]) / FACTOR_SCALE;
        }
    }

    function debtValue(address who) public view returns (uint256 value) {
        for (uint256 i = 0; i < markets.length; i++) {
            HToken m = HToken(markets[i]);
            uint256 debt = m.borrowBalance(who);
            if (debt == 0) continue;
            value += (debt * oracle.price(address(m.underlying()))) / 1e18;
        }
    }

    function borrowAllowed(address market, address borrower, uint256 amount)
        external
        view
        returns (bool)
    {
        require(isMarket[market], "not listed");
        uint256 extra = (amount * oracle.price(address(HToken(market).underlying()))) / 1e18;
        return collateralValue(borrower) >= debtValue(borrower) + extra;
    }
}
