// SPDX-License-Identifier: MIT
pragma solidity 0.8.25;

/// @notice Minimal Compound V3 Comet surface used by the modules.
/// @dev    Mirrors https://github.com/compound-finance/comet/blob/main/contracts/CometMainInterface.sol
///         The Auto-Rebalancer uses `supplyTo` / `withdrawTo` so the recipient is pinned
///         in calldata, eliminating a parameter-redirection risk class.
interface IComet {
    function supply(address asset, uint256 amount) external;
    function supplyTo(address dst, address asset, uint256 amount) external;

    function withdraw(address asset, uint256 amount) external;
    function withdrawTo(address to, address asset, uint256 amount) external;

    function baseToken() external view returns (address);
    function balanceOf(address account) external view returns (uint256);
}
