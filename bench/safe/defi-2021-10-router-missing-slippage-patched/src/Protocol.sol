// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

interface IERC20 {
    function transfer(address to, uint256 amt) external returns (bool);
    function transferFrom(address from, address to, uint256 amt) external returns (bool);
    function approve(address spender, uint256 amt) external returns (bool);
    function balanceOf(address who) external view returns (uint256);
}

contract Protocol {
    IERC20 public a;
    IERC20 public b;
    uint256 public rA;
    uint256 public rB;

    constructor(address _a, address _b, uint256 _rA, uint256 _rB) {
        a = IERC20(_a);
        b = IERC20(_b);
        rA = _rA;
        rB = _rB;
    }

    function swapAToB(uint256 aIn, uint256 minOut) external returns (uint256 out) {
        a.transferFrom(msg.sender, address(this), aIn);
        out = (rB * aIn) / (rA + aIn);
        require(out >= minOut, "slippage");
        rA += aIn;
        rB -= out;
        b.transfer(msg.sender, out);
    }

    function swapBToA(uint256 bIn, uint256 minOut) external returns (uint256 out) {
        b.transferFrom(msg.sender, address(this), bIn);
        out = (rA * bIn) / (rB + bIn);
        require(out >= minOut, "slippage");
        rB += bIn;
        rA -= out;
        a.transfer(msg.sender, out);
    }
}
