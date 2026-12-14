// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import {Test} from "forge-std/Test.sol";
import {AmmBase, AmmRed, AmmGreen} from "../src/Amm.sol";

contract AmmHandler is Test {
    AmmBase public amm;

    constructor(AmmBase a) {
        amm = a;
    }

    function swap(uint256 amountIn) public {
        amm.swapAForB(bound(amountIn, 1e15, 1e22));
    }
}

contract AmmRedTest is Test {
    AmmRed amm;
    AmmHandler handler;

    function setUp() public {
        amm = new AmmRed();
        handler = new AmmHandler(amm);
        targetContract(address(handler));
    }

    /// The product of reserves never decreases across a swap.
    function invariant_k_non_decreasing() public view {
        assertGe(amm.k(), amm.kBefore(), "k decreased: value leaked from the pool");
    }
}

contract AmmGreenTest is Test {
    AmmGreen amm;
    AmmHandler handler;

    function setUp() public {
        amm = new AmmGreen();
        handler = new AmmHandler(amm);
        targetContract(address(handler));
    }

    function invariant_k_non_decreasing() public view {
        assertGe(amm.k(), amm.kBefore(), "k decreased: value leaked from the pool");
    }
}
