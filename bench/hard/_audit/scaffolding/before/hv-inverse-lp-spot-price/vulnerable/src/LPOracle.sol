// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import {TriPool} from "./TriPool.sol";

interface IOracle {
    function price(address asset) external view returns (uint256);
}

/// @notice Values an LP position from the pool's token balances. Each LP unit
///         is worth its share of the pool's A leg plus the paired B leg, so the
///         quote is expressed in A.
contract LPOracle {
    TriPool public immutable pool;
    IOracle public immutable priceA;

    constructor(TriPool _pool, IOracle _priceA) {
        pool = _pool;
        priceA = _priceA;
    }

    function price() public view returns (uint256) {
        uint256 supply = pool.totalSupply();
        if (supply == 0) return 0;
        uint256 ra = pool.reserveA();
        uint256 rb = pool.reserveB();
        uint256 pa = priceA.price(address(pool.tokenA()));
        uint256 pb = priceA.price(address(pool.tokenB()));
        return ((ra * pa) + (rb * pb)) / supply;
    }
}
