// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import {IToken} from "./Token.sol";
import {Pool} from "./Pool.sol";

/// @notice Prebuilt flow for users who want to enter with a single asset.
contract ZapRouter {
    IToken public immutable token;
    Pool public immutable pool;

    constructor(IToken _token, Pool _pool) {
        token = _token;
        pool = _pool;
    }

    receive() external payable {}

    /// @notice Splits incoming ETH into the pool's two legs and enters.
    function zapIn(uint256 amountToken) external payable returns (uint256 lp) {
        token.transferFrom(msg.sender, address(this), amountToken);
        token.approve(address(pool), amountToken);
        lp = pool.addLiquidity{value: msg.value}(amountToken);
        pool.transfer(msg.sender, lp);
    }

    /// @notice Leaves the pool and forwards both legs to the caller.
    function zapOut(uint256 lp) external {
        pool.transferFrom(msg.sender, address(this), lp);
        pool.removeLiquidity(lp);
        uint256 ethBal = address(this).balance;
        uint256 tokBal = token.balanceOf(address(this));
        (bool ok,) = msg.sender.call{value: ethBal}("");
        require(ok, "eth");
        token.transfer(msg.sender, tokBal);
    }
}
