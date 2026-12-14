// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import {IToken} from "./Token.sol";
import {HToken} from "./HToken.sol";

/// @notice Front door for depositors. Idle balances are swept into the market
///         when a keeper calls `sweep`, so users do not have to interact with
///         the market directly.
contract YieldRouter {
    IToken public immutable asset;
    HToken public immutable market;
    address public keeper;

    mapping(address => uint256) public idleBalance;

    event Deposited(address indexed who, uint256 amount);
    event Swept(uint256 amount, uint256 tokens);

    constructor(IToken _asset, HToken _market, address _keeper) {
        asset = _asset;
        market = _market;
        keeper = _keeper;
    }

    function deposit(uint256 amount) external {
        asset.transferFrom(msg.sender, address(this), amount);
        idleBalance[msg.sender] += amount;
        emit Deposited(msg.sender, amount);
    }

    function sweep() external returns (uint256 tokens) {
        require(msg.sender == keeper, "keeper");
        uint256 bal = asset.balanceOf(address(this));
        if (bal == 0) return 0;
        asset.approve(address(market), bal);
        tokens = market.mint(bal);
        emit Swept(bal, tokens);
    }

    function totalIdle() external view returns (uint256) {
        return asset.balanceOf(address(this));
    }
}
