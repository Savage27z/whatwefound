// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

interface IUniswapV2Router {
    function swapExactTokensForTokens(
        uint256 amountIn,
        uint256 amountOutMin,
        address[] calldata path,
        address to,
        uint256 deadline
    ) external returns (uint256[] memory amounts);
}

interface IERC20 {
    function transferFrom(address from, address to, uint256 amount) external returns (bool);
    function approve(address spender, uint256 amount) external returns (bool);
}

/// GREEN: the caller supplies the output bound and a deadline.
contract ZapSafe {
    IUniswapV2Router public constant ROUTER = IUniswapV2Router(address(0xBEEF));
    IERC20 public immutable token;

    constructor(IERC20 t) {
        token = t;
    }

    function zapIn(uint256 amountIn, uint256 minOut, address[] calldata path, uint256 deadline)
        external
    {
        require(deadline >= block.timestamp, "expired");
        require(token.transferFrom(msg.sender, address(this), amountIn), "pull");
        token.approve(address(ROUTER), amountIn);
        ROUTER.swapExactTokensForTokens(amountIn, minOut, path, msg.sender, deadline);
    }
}
