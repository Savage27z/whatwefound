// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

abstract contract AmmBase {
    uint256 public reserveA = 1e24;
    uint256 public reserveB = 1e24;
    uint256 public kBefore;

    function swapAForB(uint256 amountIn) public virtual returns (uint256);

    function k() public view returns (uint256) {
        return reserveA * reserveB;
    }
}

contract AmmRed is AmmBase {
    /// RED: denominator omits the input amount.
    function swapAForB(uint256 amountIn) public override returns (uint256 amountOut) {
        uint256 a = amountIn % (reserveA / 2 + 1);
        if (a == 0) return 0;
        kBefore = reserveA * reserveB;
        amountOut = (reserveB * a) / reserveA;
        reserveA += a;
        reserveB -= amountOut;
    }
}

contract AmmGreen is AmmBase {
    /// GREEN: 0.3% fee constant-product curve.
    function swapAForB(uint256 amountIn) public override returns (uint256 amountOut) {
        uint256 a = amountIn % (reserveA / 2 + 1);
        if (a == 0) return 0;
        kBefore = reserveA * reserveB;
        uint256 inWithFee = a * 997;
        amountOut = (reserveB * inWithFee) / (reserveA * 1000 + inWithFee);
        reserveA += a;
        reserveB -= amountOut;
    }
}
