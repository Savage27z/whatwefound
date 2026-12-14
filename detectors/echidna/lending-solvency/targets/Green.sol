// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

/// Lending solvency, GREEN variant: withdrawal keeps the position inside the LTV.
contract LendingGreen {
    uint256 public constant LTV_BPS = 7500; // 75%

    mapping(address => uint256) public collateral; // 1:1 with USD in this model
    mapping(address => uint256) public debt;
    mapping(address => uint256) public cash;
    address[3] public actors;

    constructor() {
        actors[0] = address(0x10000);
        actors[1] = address(0x20000);
        actors[2] = address(0x30000);
    }

    // Amounts are clamped inside the contract so the fuzzer's raw 256-bit values land
    // in the valid domain and every random call actually executes.
    function faucet(uint256 amount) external {
        cash[msg.sender] += (amount % 1e21) + 1;
    }

    function depositCollateral(uint256 amount) external {
        uint256 a = amount % (cash[msg.sender] + 1);
        cash[msg.sender] -= a;
        collateral[msg.sender] += a;
    }

    function borrow(uint256 amount) external {
        uint256 maxBorrow = (collateral[msg.sender] * LTV_BPS) / 10_000 - debt[msg.sender];
        uint256 a = amount % (maxBorrow + 1);
        debt[msg.sender] += a;
        cash[msg.sender] += a;
    }

    function repay(uint256 amount) external {
        uint256 a = amount % (debt[msg.sender] + 1);
        if (a > cash[msg.sender]) a = cash[msg.sender];
        cash[msg.sender] -= a;
        debt[msg.sender] -= a;
    }

    /// GREEN: the post-withdrawal position must still satisfy the LTV bound.
    function withdrawCollateral(uint256 amount) external {
        uint256 a = amount % (collateral[msg.sender] + 1);
        uint256 remaining = collateral[msg.sender] - a;
        require(debt[msg.sender] <= (remaining * LTV_BPS) / 10_000, "undercollateralised");
        collateral[msg.sender] = remaining;
        cash[msg.sender] += a;
    }

    function echidna_debt_is_covered() public view returns (bool) {
        for (uint256 i = 0; i < actors.length; i++) {
            if (debt[actors[i]] > collateral[actors[i]]) return false;
        }
        return true;
    }
}
