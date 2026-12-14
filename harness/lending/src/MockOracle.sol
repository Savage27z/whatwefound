// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

/// @notice Single-asset price feed with a settable price, used to drive the
///         "price moves" leg of the lending handler.
/// @dev No staleness or deviation checks on purpose: the harness fuzzes the pool,
///      not the oracle. When pointing this at a real protocol, bind the handler to
///      the real oracle's update entrypoint (or vm.mockCall it) instead.
contract MockOracle {
    uint256 public price; // price of 1 unit of collateral, quoted in debt-asset base units, WAD-scaled
    address public immutable pool;

    error OnlyPool();

    modifier onlyPool() {
        if (msg.sender != pool) revert OnlyPool();
        _;
    }

    constructor(uint256 _price) {
        price = _price;
        pool = msg.sender;
    }

    function getPrice() external view returns (uint256) {
        return price;
    }

    /// @notice Price updates are permissioned to the pool so that the price can
    ///         only ever change through a fuzzed handler call (traced in the run).
    function setPrice(uint256 newPrice) external onlyPool {
        price = newPrice;
    }
}
