// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import {MockERC20} from "./MockERC20.sol";
import {MockOracle} from "./MockOracle.sol";
import {Math} from "./Math.sol";

/// @notice One-collateral / one-debt money market with LTV checks, a liquidation
///         bonus and per-user simple interest accrual.
///
/// Accounting model (this is what the invariants pin down):
///   totalBorrows   == sum of userDebt over all users            (exact, no dust)
///   totalCollateral== sum of userCollateral over all users       (exact)
///   liquidity      == debt asset the pool believes it holds
///   collateral.balanceOf(pool) >= totalCollateral                (backing)
///   debt.balanceOf(pool)       >= liquidity                      (backing)
///
/// Interest is accrued per user on touch (`_accrue`). That keeps
/// `totalBorrows == sum(userDebt)` exact instead of drifting by rounding, which
/// is what index-based accrual does; see README "what this does not catch".
contract MockLendingPool {
    using Math for uint256;

    uint256 internal constant WAD = 1e18;

    MockERC20 public immutable collateralAsset;
    MockERC20 public immutable debtAsset;
    MockOracle public immutable oracle;

    /// @notice Collateral factor used for new borrowing, WAD.
    uint256 public collateralThreshold;
    /// @notice Collateral factor used to decide whether a position is liquidatable, WAD.
    uint256 public liquidationThreshold;
    /// @notice Liquidator bonus on the seized value, WAD.
    uint256 public liquidationBonus;
    /// @notice Simple interest per second on outstanding debt, WAD (1e10 ≈ 31.5%/yr).
    uint256 public interestRatePerSecond;

    mapping(address => uint256) public userCollateral;
    mapping(address => uint256) public userDebt;
    mapping(address => uint256) public lastAccrual;

    uint256 public totalCollateral;
    uint256 public totalBorrows;
    uint256 public liquidity;
    /// @notice Debt written off because a liquidation could not seize enough collateral.
    uint256 public badDebt;

    event SupplyCollateral(address indexed user, uint256 amount);
    event WithdrawCollateral(address indexed user, uint256 amount);
    event Borrow(address indexed user, uint256 amount);
    event Repay(address indexed user, uint256 amount);
    event Liquidate(address indexed borrower, address indexed liquidator, uint256 repaid, uint256 seized);
    event BadDebt(address indexed borrower, uint256 amount);
    event InterestAccrued(address indexed user, uint256 amount);
    event PriceUpdated(uint256 price);

    error ZeroAmount();
    error InsufficientLiquidity();
    error PositionHealthy();
    error Unhealthy();
    error ExceedsAllowance();

    constructor(
        MockERC20 _collateral,
        MockERC20 _debt,
        uint256 _price,
        uint256 _collateralThreshold,
        uint256 _liquidationThreshold,
        uint256 _liquidationBonus
    ) {
        collateralAsset = _collateral;
        debtAsset = _debt;
        oracle = new MockOracle(_price);
        collateralThreshold = _collateralThreshold;
        liquidationThreshold = _liquidationThreshold;
        liquidationBonus = _liquidationBonus;
        interestRatePerSecond = 1e10;
    }

    // ---------------------------------------------------------------- views

    function collateralPrice() public view returns (uint256) {
        return oracle.getPrice();
    }

    function collateralValue(address user) public view returns (uint256) {
        return userCollateral[user].mulDiv(collateralPrice(), WAD);
    }

    /// @notice Debt is denominated in an asset treated as 1:1 with the value unit.
    function debtValue(address user) public view returns (uint256) {
        return userDebt[user];
    }

    function borrowLimitInValue(address user) public view returns (uint256) {
        return collateralValue(user).mulDiv(collateralThreshold, WAD);
    }

    function isHealthy(address user) public view returns (bool) {
        return debtValue(user) <= borrowLimitInValue(user);
    }

    function isLiquidatable(address user) public view returns (bool) {
        return userDebt[user] > 0 && debtValue(user) > collateralValue(user).mulDiv(liquidationThreshold, WAD);
    }

    /// @notice Largest amount of collateral `user` may withdraw and stay healthy.
    function maxWithdraw(address user) public view returns (uint256) {
        uint256 price = collateralPrice();
        if (price == 0) return 0;
        uint256 freeValue;
        uint256 needed = userDebt[user].mulDiv(WAD, collateralThreshold);
        uint256 cv = collateralValue(user);
        if (cv > needed) freeValue = cv - needed;
        return freeValue.mulDiv(WAD, price);
    }

    /// @notice Largest additional borrow allowed by the collateral factor and by liquidity.
    function maxBorrow(address user) public view returns (uint256) {
        uint256 limit = borrowLimitInValue(user);
        uint256 spent = debtValue(user);
        uint256 headroom = limit > spent ? limit - spent : 0;
        return headroom < liquidity ? headroom : liquidity;
    }

    // ------------------------------------------------------------ mutations

    function supplyCollateral(uint256 amount) external {
        if (amount == 0) revert ZeroAmount();
        collateralAsset.transferFrom(msg.sender, address(this), amount);
        userCollateral[msg.sender] += amount;
        totalCollateral += amount;
        emit SupplyCollateral(msg.sender, amount);
    }

    function withdrawCollateral(uint256 amount) external {
        if (amount == 0) revert ZeroAmount();
        if (amount > userCollateral[msg.sender]) revert ExceedsAllowance();
        _accrue(msg.sender);
        if (amount > maxWithdraw(msg.sender)) revert Unhealthy();
        userCollateral[msg.sender] -= amount;
        totalCollateral -= amount;
        collateralAsset.transfer(msg.sender, amount);
        emit WithdrawCollateral(msg.sender, amount);
    }

    function borrow(uint256 amount) external {
        if (amount == 0) revert ZeroAmount();
        _accrue(msg.sender);
        if (amount > liquidity) revert InsufficientLiquidity();
        if (amount > maxBorrow(msg.sender)) revert Unhealthy();
        userDebt[msg.sender] += amount;
        totalBorrows += amount;
        liquidity -= amount;
        debtAsset.transfer(msg.sender, amount);
        emit Borrow(msg.sender, amount);
    }

    function repay(uint256 amount) external {
        if (amount == 0) revert ZeroAmount();
        _accrue(msg.sender);
        uint256 debt = userDebt[msg.sender];
        if (amount > debt) amount = debt;
        userDebt[msg.sender] = debt - amount;
        totalBorrows -= amount;
        liquidity += amount;
        debtAsset.transferFrom(msg.sender, address(this), amount);
        emit Repay(msg.sender, amount);
    }

    function liquidate(address borrower, uint256 repayAmount) external {
        if (repayAmount == 0) revert ZeroAmount();
        _accrue(borrower);
        if (!isLiquidatable(borrower)) revert PositionHealthy();

        uint256 debt = userDebt[borrower];
        if (repayAmount > debt) repayAmount = debt;

        uint256 price = collateralPrice();
        uint256 seizeAmount = repayAmount.mulDiv(WAD + liquidationBonus, WAD).mulDiv(WAD, price);
        uint256 collateralHeld = userCollateral[borrower];
        if (seizeAmount > collateralHeld) {
            seizeAmount = collateralHeld;
            repayAmount = seizeAmount.mulDiv(price, WAD).mulDiv(WAD, WAD + liquidationBonus);
            if (repayAmount > debt) repayAmount = debt;
        }

        debtAsset.transferFrom(msg.sender, address(this), repayAmount);
        liquidity += repayAmount;
        userDebt[borrower] = debt - repayAmount;
        totalBorrows -= repayAmount;

        userCollateral[borrower] = collateralHeld - seizeAmount;
        totalCollateral -= seizeAmount;
        collateralAsset.transfer(msg.sender, seizeAmount);
        emit Liquidate(borrower, msg.sender, repayAmount, seizeAmount);

        if (userCollateral[borrower] == 0 && userDebt[borrower] > 0) {
            uint256 writtenOff = userDebt[borrower];
            userDebt[borrower] = 0;
            totalBorrows -= writtenOff;
            badDebt += writtenOff;
            emit BadDebt(borrower, writtenOff);
        }
    }

    /// @notice Charges interest earned since the last touch to `user`.
    function poke(address user) external {
        _accrue(user);
    }

    function setPrice(uint256 newPrice) external {
        oracle.setPrice(newPrice);
        emit PriceUpdated(newPrice);
    }

    /// @notice Lender-side deposit of debt asset, increasing borrowable liquidity.
    function provideLiquidity(uint256 amount) external {
        if (amount == 0) revert ZeroAmount();
        debtAsset.transferFrom(msg.sender, address(this), amount);
        liquidity += amount;
    }

    /// @notice Withdraw idle debt-asset liquidity that is not lent out.
    function withdrawLiquidity(uint256 amount) external {
        if (amount == 0) revert ZeroAmount();
        if (amount > liquidity) revert InsufficientLiquidity();
        liquidity -= amount;
        if (debtAsset.balanceOf(address(this)) < liquidity) revert InsufficientLiquidity();
        debtAsset.transfer(msg.sender, amount);
    }

    function accrue(address user) external {
        _accrue(user);
    }

    function _accrue(address user) internal {
        uint256 last = lastAccrual[user];
        if (last == 0) {
            lastAccrual[user] = block.timestamp;
            return;
        }
        uint256 dt = block.timestamp - last;
        if (dt == 0) return;
        lastAccrual[user] = block.timestamp;
        uint256 debt = userDebt[user];
        if (debt == 0) return;
        uint256 interest = debt.mulDiv(interestRatePerSecond * dt, WAD);
        if (interest == 0) return;
        userDebt[user] = debt + interest;
        totalBorrows += interest;
        emit InterestAccrued(user, interest);
    }
}
