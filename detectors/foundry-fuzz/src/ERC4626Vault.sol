// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

/// Self-contained ERC-4626-ish vault with an internal mock asset and an attack
/// harness. `VaultRed` prices shares off the raw token balance; `VaultGreen` uses
/// OpenZeppelin-style virtual shares with a 12-decimal offset.
abstract contract VaultBase {
    uint256 public assetTotalSupply;
    mapping(address => uint256) public assetBalance;

    uint256 public totalSupply;
    mapping(address => uint256) public balanceOf;

    address internal constant ATTACKER = address(0xA11CE);
    address internal constant VICTIM = address(0xB0B);

    int256 public lastProfit;

    function totalAssets() public view returns (uint256) {
        return assetBalance[address(this)];
    }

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

    function convertToShares(uint256 assets) public view virtual returns (uint256);

    function previewRedeem(uint256 shares) public view virtual returns (uint256);

    function _depositFrom(address from, uint256 assets, address to) internal returns (uint256) {
        require(assets > 0, "zero");
        uint256 shares = convertToShares(assets);
        require(_pull(from, assets), "pull");
        totalSupply += shares;
        balanceOf[to] += shares;
        return shares;
    }

    function _redeemFor(address from, uint256 shares) internal returns (uint256) {
        require(balanceOf[from] >= shares, "shares");
        uint256 assets = previewRedeem(shares);
        balanceOf[from] -= shares;
        totalSupply -= shares;
        require(_push(from, assets), "push");
        return assets;
    }

    /// deposit 1 wei -> donate -> victim deposit -> attacker redeem, on fresh state.
    function attack(uint256 donation, uint256 victimAmount) public {
        donation = bound256(donation, 0, 1e27);
        victimAmount = bound256(victimAmount, 0, 1e27);

        totalSupply = 0;
        balanceOf[ATTACKER] = 0;
        balanceOf[VICTIM] = 0;
        assetBalance[address(this)] = 0;
        assetBalance[ATTACKER] = 1 + donation;
        assetBalance[VICTIM] = victimAmount;

        _depositFrom(ATTACKER, 1, ATTACKER);
        require(_pull(ATTACKER, donation), "donation");
        _depositFrom(VICTIM, victimAmount, VICTIM);

        uint256 shares = balanceOf[ATTACKER];
        if (shares > 0) _redeemFor(ATTACKER, shares);
        lastProfit = int256(assetBalance[ATTACKER]) - int256(1 + donation);
    }

    function bound256(uint256 x, uint256 lo, uint256 hi) internal pure returns (uint256) {
        if (hi < lo) return lo;
        return lo + (x % (hi - lo + 1));
    }
}

contract VaultRed is VaultBase {
    /// RED: no virtual offset; price is totalAssets/totalSupply.
    function convertToShares(uint256 assets) public view override returns (uint256) {
        uint256 supply = totalSupply;
        uint256 total = totalAssets();
        if (supply == 0 || total == 0) return assets;
        return (assets * supply) / total;
    }

    function previewRedeem(uint256 shares) public view override returns (uint256) {
        if (totalSupply == 0) return 0;
        return (shares * totalAssets()) / totalSupply;
    }
}

contract VaultGreen is VaultBase {
    uint256 internal constant VIRTUAL_SHARES = 1e12;

    /// GREEN: virtual assets/shares with a decimals offset.
    function convertToShares(uint256 assets) public view override returns (uint256) {
        return (assets * (totalSupply + VIRTUAL_SHARES)) / (totalAssets() + 1);
    }

    function previewRedeem(uint256 shares) public view override returns (uint256) {
        return (shares * (totalAssets() + 1)) / (totalSupply + VIRTUAL_SHARES);
    }
}
