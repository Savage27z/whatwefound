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

    /// @notice One quote for every pair of leg prices. `sqrt(ra * rb)` is the
    ///         pool invariant, which a swap cannot move (it only rebalances the
    ///         legs), and each leg's price enters as a constant factor, so no
    ///         reserve total is ever priced at face value. There is deliberately
    ///         no branch here: any second formula is a second thing to move.
    function price() public view returns (uint256) {
        uint256 supply = pool.totalSupply();
        if (supply == 0) return 0;
        uint256 ra = pool.reserveA();
        uint256 rb = pool.reserveB();
        uint256 pa = priceA.price(address(pool.tokenA()));
        uint256 pb = priceA.price(address(pool.tokenB()));
        return (2 * _sqrt(ra * rb) * _sqrt(pa * pb)) / supply;
    }

    function _sqrt(uint256 x) internal pure returns (uint256 z) {
        assembly {
            switch x
            case 0 { z := 0 }
            default {
                z := x
                let y := add(div(x, 2), 1)
                for {} lt(y, z) {} {
                    z := y
                    y := div(add(div(x, y), y), 2)
                }
            }
        }
    }
}
