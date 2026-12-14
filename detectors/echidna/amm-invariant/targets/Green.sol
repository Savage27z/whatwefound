// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

/// Constant-product AMM, GREEN variant: Uniswap-V2 style 0.3% fee curve, k is monotone.
contract AmmGreen {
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
        uint256 inWithFee = a * 997;
        amountOut = (reserveB * inWithFee) / (reserveA * 1000 + inWithFee); // GREEN
        reserveA += a;
        reserveB -= amountOut;
    }

    function echidna_k_non_decreasing() public view returns (bool) {
        return reserveA * reserveB >= kBefore;
    }
}
