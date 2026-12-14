// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import {IToken} from "./Token.sol";
import {IMarketView, RiskEngine} from "./RiskEngine.sol";
import {Reserves} from "./Reserves.sol";

interface IOracle {
    function price() external view returns (uint256);
}

/// @notice Single-asset isolated pool. Suppliers hold a share of `totalSupplied`;
///         borrowers post the same asset as collateral.
contract Market {
    uint256 public constant RATE = 1e18;

    IToken public immutable asset;
    RiskEngine public immutable risk;
    Reserves public immutable reserves;
    IOracle public immutable oracle;
    address public immutable admin;

    uint256 public totalSupplied;
    uint256 public totalBorrowed;

    mapping(address => uint256) public supplied;
    mapping(address => uint256) public collateralOf;
    mapping(address => uint256) public debtOf;
    mapping(address => bool) public isKeeper;

    event Supply(address indexed who, uint256 amount);
    event Borrow(address indexed who, uint256 amount);
    event Liquidate(address indexed who, address indexed by, uint256 repaid, uint256 seized);

    constructor(IToken _asset, RiskEngine _risk, Reserves _reserves, IOracle _oracle) {
        asset = _asset;
        risk = _risk;
        reserves = _reserves;
        oracle = _oracle;
        admin = msg.sender;
    }

    function price() public view returns (uint256) {
        return oracle.price();
    }

    function setKeeper(address who, bool allowed) external {
        require(msg.sender == admin, "not admin");
        isKeeper[who] = allowed;
    }

    function supply(uint256 amount) external {
        asset.transferFrom(msg.sender, address(this), amount);
        supplied[msg.sender] += amount;
        totalSupplied += amount;
        emit Supply(msg.sender, amount);
    }

    function post(uint256 amount) external {
        asset.transferFrom(msg.sender, address(this), amount);
        collateralOf[msg.sender] += amount;
    }

    function borrow(uint256 amount) external {
        require(asset.balanceOf(address(this)) >= amount, "liquidity");
        debtOf[msg.sender] += amount;
        totalBorrowed += amount;
        asset.transfer(msg.sender, amount);
        require(risk.health(msg.sender, IMarketView(address(this))) >= RATE, "health");
        emit Borrow(msg.sender, amount);
    }

    function repay(uint256 amount) external {
        if (amount > debtOf[msg.sender]) amount = debtOf[msg.sender];
        asset.transferFrom(msg.sender, address(this), amount);
        debtOf[msg.sender] -= amount;
        totalBorrowed -= amount;
    }

    function withdrawCollateral(uint256 amount) external {
        require(collateralOf[msg.sender] >= amount, "collateral");
        collateralOf[msg.sender] -= amount;
        asset.transfer(msg.sender, amount);
        require(risk.health(msg.sender, IMarketView(address(this))) >= RATE, "health");
    }

    /// @notice Housekeeping entry point: move unneeded collateral out of a
    ///         position and into the protocol reserve. Keepers may do this for
    ///         any account that carries a borrow to keep covered; the account
    ///         itself is trusted to size its own donation.
    function donateToReserves(address account, uint256 amount) external {
        require(msg.sender == account || (isKeeper[msg.sender] && debtOf[account] != 0), "not authorised");
        require(collateralOf[account] >= amount, "collateral");
        collateralOf[account] -= amount;
        reserves.park(account, amount);
        require(risk.health(account, IMarketView(address(this))) >= RATE, "health");
    }

    function liquidate(address who, uint256 repayAmount) external {
        require(risk.health(who, IMarketView(address(this))) < RATE, "healthy");
        uint256 debt = debtOf[who];
        if (repayAmount > debt) repayAmount = debt;
        uint256 bonus = risk.liquidationBonus(who, IMarketView(address(this)));
        uint256 held = collateralOf[who];
        uint256 seize;
        unchecked {
            seize = (repayAmount * (RATE + bonus)) / RATE;
            if (seize > held) {
                seize = held;
                repayAmount = (seize * RATE) / (RATE + bonus);
            }
        }

        asset.transferFrom(msg.sender, address(this), repayAmount);
        debtOf[who] -= repayAmount;
        totalBorrowed -= repayAmount;
        collateralOf[who] -= seize;
        asset.transfer(msg.sender, seize);
        emit Liquidate(who, msg.sender, repayAmount, seize);
    }
}
