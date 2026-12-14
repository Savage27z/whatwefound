// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import {StablePool} from "./StablePool.sol";

/// @notice Values LP shares for the risk layer. The quote is read straight from
///         the pool so a position is marked at the same price the pool trades at.
contract BPTOracle {
    StablePool public immutable pool;

    constructor(StablePool _pool) {
        pool = _pool;
    }

    function price() external view returns (uint256) {
        return pool.getRate();
    }
}
