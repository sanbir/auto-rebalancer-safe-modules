// SPDX-License-Identifier: MIT
pragma solidity 0.8.25;

import {IERC4626Min} from "./IERC4626Min.sol";

/// @notice Minimal Ethena sUSDe / sENA (StakedUSDeV2) surface.
/// @dev    Verified against the live sUSDe at 0x9D39A5DE30e57443BfF2A8307A4256c8797A3497.
///
///         Two withdrawal regimes:
///           - `cooldownDuration > 0` (default on mainnet, currently 7 days):
///               ERC-4626 `withdraw`/`redeem` revert; users must call
///               `cooldownAssets(assets)` or `cooldownShares(shares)` first,
///               wait for `cooldownDuration`, then call `unstake(receiver)`.
///           - `cooldownDuration == 0` (admin can set):
///               ERC-4626 `withdraw`/`redeem` work normally; cooldown functions revert.
///
///         The Auto-Rebalancer modules cover the cooldown path because that is what
///         is live today. `unstake` claims the previously-cooled-down assets to `receiver`.
interface IStakedUSDe is IERC4626Min {
    function cooldownAssets(uint256 assets) external returns (uint256 shares);
    function cooldownShares(uint256 shares) external returns (uint256 assets);
    function unstake(address receiver) external;

    function cooldownDuration() external view returns (uint24);

    function cooldowns(address user) external view returns (uint104 cooldownEnd, uint152 underlyingAmount);
}
