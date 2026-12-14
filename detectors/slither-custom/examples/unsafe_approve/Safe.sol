// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

interface IERC20 {
    function approve(address spender, uint256 amount) external returns (bool);
    function allowance(address owner, address spender) external view returns (uint256);
}

/// GREEN: bounded amount, and the allowance is cleared first so USDT-like tokens work.
contract ApproverSafe {
    IERC20 public immutable token;
    address public immutable router;

    constructor(IERC20 t, address r) {
        token = t;
        router = r;
    }

    function approveRouter(uint256 amount) external {
        if (token.allowance(address(this), router) != 0) {
            require(token.approve(router, 0), "reset");
        }
        require(token.approve(router, amount), "approve");
    }
}
