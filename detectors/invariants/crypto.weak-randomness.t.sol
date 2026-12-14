// SPDX-License-Identifier: MIT
pragma solidity ^0.8.20;

import {Test} from "forge-std/Test.sol";

/// Raffle that draws from block attributes: the caller can predict and grind the outcome.
contract RaffleStub {
    address[] public players;
    address public winner;
    uint256 public drawCount;

    function playerCount() external view returns (uint256) {
        return players.length;
    }

    function playerAt(uint256 i) external view returns (address) {
        return players[i];
    }

    function enter() external payable {
        require(msg.value == 1 ether, "fee");
        players.push(msg.sender);
    }

    // BUG SHAPE: entropy from block attributes + caller-visible values
    function draw() external returns (address) {
        require(players.length > 0, "empty");
        uint256 idx = uint256(keccak256(abi.encodePacked(block.timestamp, block.prevrandao, players.length))) % players.length;
        winner = players[idx];
        drawCount++;
        return winner;
    }
}

contract RaffleHandler is Test {
    RaffleStub public raffle;

    constructor(RaffleStub r) { raffle = r; }

    function enter() public {
        vm.deal(address(this), 1 ether);
        raffle.enter{value: 1 ether}();
    }

    /// Simulate-and-abort: only submit when the predicted winner is us.
    function grindAndDraw(uint256 attempts) public {
        attempts = bound(attempts, 1, 20);
        for (uint256 i; i < attempts; ++i) {
            // pick a timestamp that makes us the winner (attacker can wait for it)
            vm.warp(block.timestamp + i);
            uint256 idx = uint256(keccak256(abi.encodePacked(block.timestamp, block.prevrandao, raffle.playerCount())))
                % raffle.playerCount();
            if (raffle.playerAt(idx) == address(this)) {
                raffle.draw();
                return;
            }
        }
    }
}

contract WeakRandomnessInvariantTest is Test {
    RaffleStub raffle;
    RaffleHandler handler;

    function setUp() public {
        raffle = new RaffleStub();
        handler = new RaffleHandler(raffle);
        targetContract(address(handler));
    }

    /// The draw must not be predictable from block attributes: the caller must never be able to
    /// guarantee being the winner.
    function invariant_caller_cannot_choose_winner() public view {
        assertTrue(raffle.winner() != address(handler), "attacker predicted the draw");
    }
}
