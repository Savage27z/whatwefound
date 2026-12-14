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

/// RED: the minimum output is hardcoded to zero, so the whole price impact of the
/// transaction is extractable by a searcher.
contract ZapRed {
    IUniswapV2Router public constant ROUTER = IUniswapV2Router(address(0xBEEF));
    IERC20 public immutable token;

    constructor(IERC20 t) {
        token = t;
    }

    function zapIn(uint256 amountIn, address[] calldata path) external {
        require(token.transferFrom(msg.sender, address(this), amountIn), "pull");
        token.approve(address(ROUTER), amountIn);
        ROUTER.swapExactTokensForTokens(amountIn, 0, path, msg.sender, block.timestamp);
    }
}
