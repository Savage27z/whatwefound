// SPDX-License-Identifier: MIT
pragma solidity ^0.8.20;

import {Test} from "forge-std/Test.sol";

/// Reflexive stablecoin: collateral is the protocol's own token, redemption is instant.
contract ReflexiveStub {
    uint256 public govPrice = 10e18;   // gov token price in stable units
    uint256 public stableSupply;
    uint256 public collateralGov;
    uint256 public reserveStable = 500_000e18;

    /// mint `amt` stable against `amt` gov at the *current* price
    function mint(uint256 amt) external {
        uint256 govNeeded = (amt * 1e18) / govPrice;
        collateralGov += govNeeded;
        stableSupply += amt;
    }

    /// instant redemption at the current price -> sells gov into the same curve
    function redeem(uint256 amt) external {
        uint256 govOut = (amt * 1e18) / govPrice;
        collateralGov -= govOut;
        stableSupply -= amt;
        reserveStable -= amt;
        // the redemption itself pushes the gov price down (reflexivity)
        govPrice = (govPrice * 100) / 101;
    }

    function collateralValue() public view returns (uint256) {
        return (collateralGov * govPrice) / 1e18;
    }
}

contract ReflexiveHandler is Test {
    ReflexiveStub public stable;
    uint256 public minted;

    constructor(ReflexiveStub s) { stable = s; }

    function mint(uint256 amt) public {
        amt = bound(amt, 1e18, 100_000e18);
        stable.mint(amt);
        minted += amt;
    }

    function redeem(uint256 amt) public {
        amt = bound(amt, 0, minted);
        try stable.redeem(amt) {} catch {}
        minted -= amt;
    }

    /// bank-run: redeem everything as fast as possible
    function run() public {
        while (minted > 0 && stable.reserveStable() > 0) {
            uint256 step = minted < 10_000e18 ? minted : 10_000e18;
            try stable.redeem(step) {} catch { break; }
            minted -= step;
        }
    }
}

contract IncentiveInvariantTest is Test {
    ReflexiveStub stable;
    ReflexiveHandler handler;

    function setUp() public {
        stable = new ReflexiveStub();
        handler = new ReflexiveHandler(stable);
        targetContract(address(handler));
    }

    /// Solvency: collateral must always cover the outstanding stable supply at current prices.
    function invariant_collateral_covers_supply() public view {
        assertGe(stable.collateralValue(), stable.stableSupply(), "reflexive loop broke solvency");
    }
}
