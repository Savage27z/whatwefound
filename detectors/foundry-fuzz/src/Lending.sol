// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

/// Lending market where collateral and debt are both denominated 1:1 in USD.
abstract contract LendingBase {
    uint256 public constant LTV_BPS = 7500;
    address[3] public actors = [address(0x10000), address(0x20000), address(0x30000)];

    mapping(address => uint256) public collateral;
    mapping(address => uint256) public debt;
    mapping(address => uint256) public cash;

    function faucet(uint256 amount) public {
        cash[msg.sender] += (amount % 1e21) + 1;
    }

    function depositCollateral(uint256 amount) public {
        uint256 a = amount % (cash[msg.sender] + 1);
        cash[msg.sender] -= a;
        collateral[msg.sender] += a;
    }

    function borrow(uint256 amount) public {
        uint256 maxBorrow = (collateral[msg.sender] * LTV_BPS) / 10_000;
        if (maxBorrow <= debt[msg.sender]) return;
        uint256 a = amount % (maxBorrow - debt[msg.sender] + 1);
        debt[msg.sender] += a;
        cash[msg.sender] += a;
    }

    function repay(uint256 amount) public {
        uint256 a = amount % (debt[msg.sender] + 1);
        if (a > cash[msg.sender]) a = cash[msg.sender];
        cash[msg.sender] -= a;
        debt[msg.sender] -= a;
    }

    function withdrawCollateral(uint256 amount) public virtual;

    function isCovered() public view returns (bool) {
        for (uint256 i = 0; i < actors.length; i++) {
            if (debt[actors[i]] > collateral[actors[i]]) return false;
        }
        return true;
    }
}

contract LendingRed is LendingBase {
    /// RED: collateral can leave while debt remains.
    function withdrawCollateral(uint256 amount) public override {
        uint256 a = amount % (collateral[msg.sender] + 1);
        collateral[msg.sender] -= a;
        cash[msg.sender] += a;
    }
}

contract LendingGreen is LendingBase {
    /// GREEN: post-withdrawal position must stay inside the LTV bound.
    function withdrawCollateral(uint256 amount) public override {
        uint256 a = amount % (collateral[msg.sender] + 1);
        uint256 remaining = collateral[msg.sender] - a;
        require(debt[msg.sender] <= (remaining * LTV_BPS) / 10_000, "undercollateralised");
        collateral[msg.sender] = remaining;
        cash[msg.sender] += a;
    }
}
