// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

interface IERC20 {
    function transfer(address to, uint256 amt) external returns (bool);
    function transferFrom(address from, address to, uint256 amt) external returns (bool);
    function approve(address spender, uint256 amt) external returns (bool);
    function balanceOf(address who) external view returns (uint256);
}

contract Pair {
    uint256 public rA;
    uint256 public rB;
    IERC20 public a;
    IERC20 public b;

    constructor(uint256 ra, uint256 rb, address _a, address _b) {
        rA = ra;
        rB = rb;
        a = IERC20(_a);
        b = IERC20(_b);
    }

    function getReserves() external view returns (uint256, uint256) {
        return (rA, rB);
    }

    function swapBforA(uint256 bIn) external returns (uint256 aOut) {
        uint256 oldA = rA;
        uint256 k = rA * rB;
        b.transferFrom(msg.sender, address(this), bIn);
        rB += bIn;
        uint256 newA = k / rB;
        aOut = oldA - newA;
        rA = newA;
        a.transfer(msg.sender, aOut);
    }
}

contract Protocol {
    Pair public pair;
    IERC20 public a;
    IERC20 public b;
    uint256 public storedPrice; // oracle-set, not intra-tx manipulable
    mapping(address => uint256) public collateral;
    mapping(address => uint256) public debt;

    constructor(address _pair, address _a, address _b) {
        pair = Pair(_pair);
        a = IERC20(_a);
        b = IERC20(_b);
        storedPrice = 1e18;
    }

    function price() public view returns (uint256) {
        return storedPrice;
    }

    function deposit(uint256 amt) external {
        a.transferFrom(msg.sender, address(this), amt);
        collateral[msg.sender] += (amt * price()) / 1e18;
    }

    function borrow(uint256 amt) external {
        require(debt[msg.sender] + amt <= (collateral[msg.sender] * 70) / 100, "undercollateralized");
        debt[msg.sender] += amt;
        b.transfer(msg.sender, amt);
    }
}
