// SPDX-License-Identifier: MIT
pragma solidity 0.8.25;

/// @notice Minimal slice of the ERC-20 interface used by the modules.
/// @dev    `approve` is declared as returning a bool, but the modules drive the call
///         via the Safe (`execTransactionFromModule`) which uses low-level CALL and
///         only checks for revert vs. success. Non-standard tokens that omit the
///         return value (e.g. USDT) are therefore handled correctly.
interface IERC20Min {
    function balanceOf(address account) external view returns (uint256);
    function approve(address spender, uint256 value) external returns (bool);
    function allowance(address owner, address spender) external view returns (uint256);
    function transfer(address to, uint256 value) external returns (bool);
    function decimals() external view returns (uint8);
    function symbol() external view returns (string memory);
}
