// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

abstract contract OracleBase {
    uint256 public constant MAX_STALENESS = 3600;
    uint256 public price = 2000e18;
    uint256 public updatedAt;

    constructor() {
        updatedAt = block.timestamp;
    }

    function poke(uint256 p) public {
        price = p % 1e30;
        updatedAt = block.timestamp;
    }

    function quote() public view virtual returns (uint256);

    function isStale() public view returns (bool) {
        return block.timestamp - updatedAt > MAX_STALENESS;
    }
}

contract OracleRed is OracleBase {
    /// RED: no freshness check.
    function quote() public view override returns (uint256) {
        return price;
    }
}

contract OracleGreen is OracleBase {
    error StalePrice(uint256 age);

    /// GREEN: reverts once the feed is older than MAX_STALENESS.
    function quote() public view override returns (uint256) {
        uint256 age = block.timestamp - updatedAt;
        if (age > MAX_STALENESS) revert StalePrice(age);
        return price;
    }
}
