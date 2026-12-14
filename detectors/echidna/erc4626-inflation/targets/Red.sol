// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

/// ERC-4626 first-depositor inflation, RED variant.
///
/// The vault is self-contained: it deploys its own mock asset so Echidna can run it
/// with no constructor arguments. `attack(donation, victimAmount)` replays the classic
/// sequence (deposit 1 wei -> donate -> victim deposits -> attacker redeems) and
/// records the attacker's PnL. The property fails as soon as any donation size makes
/// the attack profitable.
contract VaultRed {
    // ---------------------------------------------------------------- mock asset
    uint256 public assetTotalSupply;
    mapping(address => uint256) public assetBalance;

    function _mint(address to, uint256 amount) internal {
        assetTotalSupply += amount;
        assetBalance[to] += amount;
    }

    function _pull(address from, uint256 amount) internal returns (bool) {
        if (assetBalance[from] < amount) return false;
        assetBalance[from] -= amount;
        assetBalance[address(this)] += amount;
        return true;
    }

    function _push(address to, uint256 amount) internal returns (bool) {
        if (assetBalance[address(this)] < amount) return false;
        assetBalance[address(this)] -= amount;
        assetBalance[to] += amount;
        return true;
    }

    // -------------------------------------------------------------------- vault
    uint256 public totalSupply;
    mapping(address => uint256) public balanceOf;

    function totalAssets() public view returns (uint256) {
        return assetBalance[address(this)];
    }

    /// RED: no virtual shares/assets, no decimals offset, and the share price is read
    /// straight off the contract's token balance.
    function convertToShares(uint256 assets) public view returns (uint256) {
        uint256 supply = totalSupply;
        uint256 total = totalAssets();
        if (supply == 0 || total == 0) return assets;
        return (assets * supply) / total;
    }

    function previewRedeem(uint256 shares) public view returns (uint256) {
        if (totalSupply == 0) return 0;
        return (shares * totalAssets()) / totalSupply;
    }

    function _depositFrom(address from, uint256 assets, address to) internal returns (uint256) {
        require(assets > 0, "zero");
        uint256 shares = convertToShares(assets); // priced before the assets land
        require(_pull(from, assets), "pull");
        totalSupply += shares;
        balanceOf[to] += shares;
        return shares;
    }

    function deposit(uint256 assets) external returns (uint256) {
        return _depositFrom(msg.sender, assets, msg.sender);
    }

    function donate(uint256 amount) external {
        require(_pull(msg.sender, amount), "pull");
    }

    function redeem(uint256 shares) external returns (uint256) {
        require(balanceOf[msg.sender] >= shares, "shares");
        uint256 assets = previewRedeem(shares);
        balanceOf[msg.sender] -= shares;
        totalSupply -= shares;
        require(_push(msg.sender, assets), "push");
        return assets;
    }

    // -------------------------------------------------------------- attack + prop
    address internal constant ATTACKER = address(0xA11CE);
    address internal constant VICTIM = address(0xB0B);
    int256 public lastProfit;

    function attack(uint256 donation, uint256 victimAmount) external {
        donation = donation % 1e27;
        victimAmount = victimAmount % 1e27;

        // every call is a fresh experiment: reset vault and actor balances
        totalSupply = 0;
        balanceOf[ATTACKER] = 0;
        balanceOf[VICTIM] = 0;
        assetBalance[address(this)] = 0;
        assetBalance[ATTACKER] = 1 + donation;
        assetBalance[VICTIM] = victimAmount;
        assetTotalSupply = 1 + donation + victimAmount;

        _depositFrom(ATTACKER, 1, ATTACKER); // 1 wei, 1 share
        require(_pull(ATTACKER, donation), "donation"); // direct transfer: price up
        _depositFrom(VICTIM, victimAmount, VICTIM); // victim rounds to 0 shares

        uint256 shares = balanceOf[ATTACKER];
        if (shares > 0) {
            uint256 assetsOut = previewRedeem(shares);
            balanceOf[ATTACKER] -= shares;
            totalSupply -= shares;
            _push(ATTACKER, assetsOut);
        }
        lastProfit = int256(assetBalance[ATTACKER]) - int256(1 + donation);
    }

    /// Property: the first-depositor sequence never earns the attacker more than one
    /// wei of integer rounding dust.
    function echidna_attacker_no_profit() public view returns (bool) {
        return lastProfit <= 1;
    }
}
