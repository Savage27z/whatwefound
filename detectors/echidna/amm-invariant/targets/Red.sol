// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

/// Constant-product AMM, RED variant: the output formula forgets to add the input to
/// the denominator, so every trade pays out more than the curve allows and k falls.
contract AmmRed {
    uint256 public reserveA;
    uint256 public reserveB;
    uint256 public kBefore;

    constructor() {
        reserveA = 1e24;
        reserveB = 1e24;
        kBefore = reserveA * reserveB;
    }

    function swapAForB(uint256 amountIn) external returns (uint256 amountOut) {
        uint256 a = amountIn % (reserveA / 2 + 1);
        if (a == 0) return 0;
        kBefore = reserveA * reserveB;
        amountOut = (reserveB * a) / reserveA; // RED: denominator misses `a`
        reserveA += a;
        reserveB -= amountOut;
    }

    function echidna_k_non_decreasing() public view returns (bool) {
        return reserveA * reserveB >= kBefore;
    }
}
