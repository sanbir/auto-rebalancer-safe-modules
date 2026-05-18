// SPDX-License-Identifier: MIT
pragma solidity 0.8.25;

/// @notice Minimal Maple Pool surface used by deposit + withdrawal modules.
/// @dev    Maple Pools are ERC-4626 vaults with a FIFO `WithdrawalManagerQueue`.
///         Withdrawal lifecycle for "manual" mode (which Auto-Rebalancer uses):
///           1. `requestRedeem(shares, owner)` — owner-initiated; pulls shares into the WM queue.
///           2. Pool delegate calls `processRedemptions` on the WM, which records
///              `manualSharesAvailable[owner]`.
///           3. `redeem(shares, receiver, owner)` — owner-initiated; sends underlying.
///
///         Verified against syrupUSDC pool 0x80ac24aA929eaF5013f6436cdA2a7ba190f5Cc0b and
///         syrupUSDT pool 0x356B8d89c1e1239Cbbb9dE4815c39A1474d5BA7D.
interface IMaplePool {
    // ERC-4626 surface
    function asset() external view returns (address);
    function deposit(uint256 assets, address receiver) external returns (uint256 shares);
    function redeem(uint256 shares, address receiver, address owner) external returns (uint256 assets);
    function balanceOf(address account) external view returns (uint256);
    function totalAssets() external view returns (uint256);
    function totalSupply() external view returns (uint256);
    function convertToAssets(uint256 shares) external view returns (uint256);
    function convertToExitAssets(uint256 shares) external view returns (uint256);
    function manager() external view returns (address);

    // Withdrawal queue
    function requestRedeem(uint256 shares, address owner) external returns (uint256 escrowShares);
    function removeShares(uint256 shares, address owner) external returns (uint256 sharesReturned);
}

interface IMaplePoolManager {
    function pool() external view returns (address);
    function poolDelegate() external view returns (address);
    function withdrawalManager() external view returns (address);
    function poolPermissionManager() external view returns (address);
}

interface IMaplePoolPermissionManager {
    function setLenderBitmaps(address[] calldata lenders, uint256[] calldata bitmaps) external;
}

interface IMapleWithdrawalManagerQueue {
    function lockedShares(address owner) external view returns (uint256);
    function requestIds(address owner) external view returns (uint128);
    function isManualWithdrawal(address owner) external view returns (bool);
    function manualSharesAvailable(address owner) external view returns (uint256);
    function pool() external view returns (address);
    function poolManager() external view returns (address);
    function processRedemptions(uint256 maxSharesToProcess) external;
    function setManualWithdrawal(address owner, bool isManual) external;
}
