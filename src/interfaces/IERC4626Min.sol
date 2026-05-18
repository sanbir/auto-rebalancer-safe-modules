// SPDX-License-Identifier: MIT
pragma solidity 0.8.25;

/// @notice Minimal slice of EIP-4626 used by the Auto-Rebalancer modules.
/// @dev    Targets: Sky (sUSDS, sDAI), Spark Savings (sUSDC), Fluid fTokens,
///         MetaMorpho (Steakhouse / Gauntlet), Ethena (sUSDe), Maple pools.
interface IERC4626Min {
    function asset() external view returns (address);
    function balanceOf(address account) external view returns (uint256);
    function totalAssets() external view returns (uint256);

    function deposit(uint256 assets, address receiver) external returns (uint256 shares);
    function mint(uint256 shares, address receiver) external returns (uint256 assets);
    function withdraw(uint256 assets, address receiver, address owner) external returns (uint256 shares);
    function redeem(uint256 shares, address receiver, address owner) external returns (uint256 assets);

    function previewDeposit(uint256 assets) external view returns (uint256 shares);
    function previewRedeem(uint256 shares) external view returns (uint256 assets);
    function previewWithdraw(uint256 assets) external view returns (uint256 shares);
    function maxDeposit(address receiver) external view returns (uint256);
    function maxRedeem(address owner) external view returns (uint256);
    function maxWithdraw(address owner) external view returns (uint256);
}
