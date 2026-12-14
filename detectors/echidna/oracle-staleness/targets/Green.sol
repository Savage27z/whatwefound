// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

/// Price feed consumer, GREEN variant: `quote()` reverts once the feed is stale.
contract OracleGreen {
    uint256 public constant MAX_STALENESS = 3600;
    uint256 public price = 2000e18;
    uint256 public updatedAt;

    constructor() {
        updatedAt = block.timestamp;
    }

    function poke(uint256 p) external {
        price = p % 1e30;
        updatedAt = block.timestamp;
    }

    error StalePrice(uint256 age);

    /// GREEN: freshness enforced.
    function quote() public view returns (uint256) {
        uint256 age = block.timestamp - updatedAt;
        if (age > MAX_STALENESS) revert StalePrice(age);
        return price;
    }

    /// Property: whenever the feed is stale, `quote()` must not answer.
    function echidna_quote_reverts_when_stale() public view returns (bool) {
        if (block.timestamp - updatedAt <= MAX_STALENESS) return true;
        (bool ok, ) = address(this).staticcall(abi.encodeWithSelector(this.quote.selector));
        return !ok;
    }
}
