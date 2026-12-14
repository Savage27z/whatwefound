// SPDX-License-Identifier: MIT
pragma solidity ^0.8.20;

import {Test} from "forge-std/Test.sol";

/// Destination side of a lock-and-mint bridge with no consumed-message guard.
contract BridgeDestStub {
    mapping(address => uint256) public wrapped;
    mapping(bytes32 => bool) public processed;

    // BUG SHAPE: no processed[id] check at all
    function executeMessage(bytes32 id, address to, uint256 amount) external {
        wrapped[to] += amount;
    }

    function guardedExecute(bytes32 id, address to, uint256 amount) external {
        require(!processed[id], "already processed");
        processed[id] = true;
        wrapped[to] += amount;
    }
}

contract ReplayHandler is Test {
    BridgeDestStub public bridge;
    bytes32 public constant MSG_ID = keccak256("deposit-1");

    constructor(BridgeDestStub b) { bridge = b; }

    function replay(uint256 times) public {
        times = bound(times, 1, 5);
        for (uint256 i; i < times; ++i) {
            bridge.executeMessage(MSG_ID, address(this), 1e18);
        }
    }
}

contract MessageReplayInvariantTest is Test {
    BridgeDestStub bridge;
    ReplayHandler handler;

    function setUp() public {
        bridge = new BridgeDestStub();
        handler = new ReplayHandler(bridge);
        targetContract(address(handler));
    }

    /// One source deposit may mint at most its amount, once.
    function invariant_one_message_one_mint() public view {
        assertLe(bridge.wrapped(address(handler)), 1e18, "message replayed");
    }
}
