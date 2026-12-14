// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import {Math} from "./Math.sol";
import {FeeOnTransferERC20} from "./FeeOnTransferERC20.sol";

/// @notice ERC-4626 vault with an entry fee charged in shares, an exit fee
///         charged in assets, and a balance-based `totalAssets`.
///
/// Deliberate design points an auditor cares about:
///  * `totalAssets() == asset.balanceOf(this)`, so a donation moves the share
///    price. The harness treats donations as *declared yield* and bounds them.
///  * deposits credit the **received** amount (balance delta), never the
///    requested amount. Flip that one line to reproduce the classic
///    fee-on-transfer accounting bug; see README.
///  * fees leave the vault (entry fee as shares to the recipient, exit fee as
///    assets to the recipient), so fees never move the share price; only yield
///    (donations) and declared losses do. That keeps the pps-move invariant sharp.
///  * rounding always favours the vault: shares out of deposit round down,
///    shares burned by withdraw round up.
///  * `convertToAssets(totalSupply) == totalAssets` exactly, because there is no
///    virtual-share offset. Vaults using OZ's `_decimalsOffset` cannot pass that
///    exact form; see README for the offset-aware variant.
contract MockERC4626 {
    using Math for uint256;

    uint256 public constant BPS = 10_000;

    FeeOnTransferERC20 public immutable asset;
    string public name;
    string public symbol;
    uint8 public immutable decimals;

    uint256 public totalSupply;
    mapping(address => uint256) public balanceOf;
    mapping(address => mapping(address => uint256)) public allowance;

    uint256 public immutable entryFeeBps;
    uint256 public immutable exitFeeBps;
    address public immutable feeRecipient;
    address public immutable lossSink;

    event Transfer(address indexed from, address indexed to, uint256 value);
    event Approval(address indexed owner, address indexed spender, uint256 value);
    event Deposit(address indexed caller, address indexed owner, uint256 assets, uint256 shares);
    event Withdraw(address indexed caller, address indexed receiver, address indexed owner, uint256 assets, uint256 shares);
    event Loss(uint256 amount);
    event Fee(uint256 sharesOrAssets, bool inShares);

    error ZeroShares();
    error ZeroAssets();
    error InsufficientBalance();
    error InsufficientAllowance();
    error ShortTransfer();

    constructor(
        FeeOnTransferERC20 _asset,
        string memory _name,
        string memory _symbol,
        uint256 _entryFeeBps,
        uint256 _exitFeeBps,
        address _feeRecipient,
        address _lossSink
    ) {
        asset = _asset;
        name = _name;
        symbol = _symbol;
        decimals = 18;
        entryFeeBps = _entryFeeBps;
        exitFeeBps = _exitFeeBps;
        feeRecipient = _feeRecipient;
        lossSink = _lossSink;
    }

    // ------------------------------------------------------------- ERC20 share

    function approve(address spender, uint256 amount) external returns (bool) {
        allowance[msg.sender][spender] = amount;
        emit Approval(msg.sender, spender, amount);
        return true;
    }

    function transfer(address to, uint256 amount) external returns (bool) {
        _transfer(msg.sender, to, amount);
        return true;
    }

    function transferFrom(address from, address to, uint256 amount) external returns (bool) {
        _spendAllowance(from, msg.sender, amount);
        _transfer(from, to, amount);
        return true;
    }

    // ---------------------------------------------------------- ERC4626 views

    function totalAssets() public view returns (uint256) {
        return asset.balanceOf(address(this));
    }

    function convertToShares(uint256 assets) public view returns (uint256) {
        uint256 supply = totalSupply;
        if (supply == 0) return assets;
        return assets.mulDiv(supply, totalAssets());
    }

    function convertToAssets(uint256 shares) public view returns (uint256) {
        uint256 supply = totalSupply;
        if (supply == 0) return shares;
        return shares.mulDiv(totalAssets(), supply);
    }

    function previewDeposit(uint256 assets) public view returns (uint256) {
        uint256 gross = convertToShares(assets);
        return gross - (gross * entryFeeBps) / BPS;
    }

    function previewMint(uint256 shares) public view returns (uint256) {
        uint256 grossShares = shares.mulDivUp(BPS, BPS - entryFeeBps);
        uint256 supply = totalSupply;
        if (supply == 0) return grossShares;
        return grossShares.mulDivUp(totalAssets(), supply);
    }

    function previewRedeem(uint256 shares) public view returns (uint256) {
        uint256 gross = convertToAssets(shares);
        return (gross * (BPS - exitFeeBps)) / BPS;
    }

    function previewWithdraw(uint256 assets) public view returns (uint256) {
        uint256 gross = assets.mulDivUp(BPS, BPS - exitFeeBps);
        return shareValueUp(gross);
    }

    /// @notice Shares needed to cover `grossAssets`, rounded up.
    function shareValueUp(uint256 grossAssets) public view returns (uint256) {
        uint256 supply = totalSupply;
        if (supply == 0) return grossAssets;
        return grossAssets.mulDivUp(supply, totalAssets());
    }

    function maxDeposit(address) public pure returns (uint256) {
        return type(uint256).max;
    }

    function maxMint(address) public pure returns (uint256) {
        return type(uint256).max;
    }

    function maxWithdraw(address owner) public view returns (uint256) {
        return previewRedeem(balanceOf[owner]);
    }

    function maxRedeem(address owner) public view returns (uint256) {
        return balanceOf[owner];
    }

    // --------------------------------------------------------- ERC4626 actions

    function deposit(uint256 assets, address receiver) external returns (uint256 shares) {
        if (assets == 0) revert ZeroAssets();
        uint256 preAssets = totalAssets();
        uint256 preSupply = totalSupply;
        uint256 received = _pullAssets(msg.sender, assets);

        uint256 gross = preSupply == 0 ? received : received.mulDiv(preSupply, preAssets);
        if (gross == 0) revert ZeroShares();
        uint256 feeShares = (gross * entryFeeBps) / BPS;
        shares = gross - feeShares;
        if (shares == 0) revert ZeroShares();
        if (feeShares > 0) {
            _mint(feeRecipient, feeShares);
            emit Fee(feeShares, true);
        }
        _mint(receiver, shares);
        emit Deposit(msg.sender, receiver, received, shares);
    }

    /// @dev `mint` is the one ERC-4626 entrypoint that cannot be made safe for a
    ///      fee-on-transfer asset: the share amount is fixed before the transfer,
    ///      so a skimmed transfer would dilute existing holders. This mock refuses
    ///      the short transfer instead of silently issuing unbacked shares.
    function mint(uint256 shares, address receiver) external returns (uint256 assets) {
        if (shares == 0) revert ZeroShares();
        uint256 preAssets = totalAssets();
        uint256 preSupply = totalSupply;
        uint256 grossShares = shares.mulDivUp(BPS, BPS - entryFeeBps);
        uint256 feeShares = grossShares - shares;
        assets = preSupply == 0 ? grossShares : grossShares.mulDivUp(preAssets, preSupply);
        uint256 received = _pullAssets(msg.sender, assets);
        if (received != assets) revert ShortTransfer();
        if (feeShares > 0) {
            _mint(feeRecipient, feeShares);
            emit Fee(feeShares, true);
        }
        _mint(receiver, shares);
        emit Deposit(msg.sender, receiver, received, shares);
    }

    function withdraw(uint256 assets, address receiver, address owner) external returns (uint256 shares) {
        if (assets == 0) revert ZeroAssets();
        uint256 gross = assets.mulDivUp(BPS, BPS - exitFeeBps);
        uint256 fee = gross - assets;
        shares = shareValueUp(gross);
        if (shares == 0) revert ZeroShares();
        _spendAllowance(owner, msg.sender, shares);
        _burn(owner, shares);
        asset.transfer(receiver, assets);
        if (fee > 0) {
            asset.transfer(feeRecipient, fee);
            emit Fee(fee, false);
        }
        emit Withdraw(msg.sender, receiver, owner, assets, shares);
    }

    function redeem(uint256 shares, address receiver, address owner) external returns (uint256 assets) {
        if (shares == 0) revert ZeroShares();
        _spendAllowance(owner, msg.sender, shares);
        uint256 gross = convertToAssets(shares);
        assets = (gross * (BPS - exitFeeBps)) / BPS;
        uint256 fee = gross - assets;
        _burn(owner, shares);
        if (assets > 0) asset.transfer(receiver, assets);
        if (fee > 0) {
            asset.transfer(feeRecipient, fee);
            emit Fee(fee, false);
        }
        emit Withdraw(msg.sender, receiver, owner, assets, shares);
    }

    /// @notice Sends value out of the vault without burning shares: a declared loss.
    function simulateLoss(uint256 amount) external returns (uint256 actual) {
        uint256 idle = totalAssets();
        actual = amount > idle ? idle : amount;
        if (actual > 0) asset.transfer(lossSink, actual);
        emit Loss(actual);
    }

    // ---------------------------------------------------------------- internals

    function _pullAssets(address from, uint256 amount) internal returns (uint256 received) {
        uint256 before = asset.balanceOf(address(this));
        asset.transferFrom(from, address(this), amount);
        received = asset.balanceOf(address(this)) - before;
    }

    function _mint(address to, uint256 amount) internal {
        totalSupply += amount;
        balanceOf[to] += amount;
        emit Transfer(address(0), to, amount);
    }

    function _burn(address from, uint256 amount) internal {
        if (balanceOf[from] < amount) revert InsufficientBalance();
        balanceOf[from] -= amount;
        totalSupply -= amount;
        emit Transfer(from, address(0), amount);
    }

    function _transfer(address from, address to, uint256 amount) internal {
        if (balanceOf[from] < amount) revert InsufficientBalance();
        balanceOf[from] -= amount;
        balanceOf[to] += amount;
        emit Transfer(from, to, amount);
    }

    function _spendAllowance(address owner, address spender, uint256 amount) internal {
        if (owner == spender) return;
        uint256 allowed = allowance[owner][spender];
        if (allowed != type(uint256).max) {
            if (allowed < amount) revert InsufficientAllowance();
            allowance[owner][spender] = allowed - amount;
        }
    }
}
