// SPDX-License-Identifier: MIT
pragma solidity 0.8.25;

import {BaseRebalancerModule} from "./BaseRebalancerModule.sol";
import {IERC20Min} from "../interfaces/IERC20Min.sol";

/// @title BaseDepositModule
/// @notice Abstract base for protocol-deposit modules that move an ERC-20 asset from
///         the Safe into a yield venue. Each concrete derived module is bound to
///         ONE Safe + ONE protocol target + ONE asset and exposes the single function
///         `deposit(uint256 amount)`.
///
///         Allowance hygiene:
///           The module sets `asset.approve(target, 0)` then `asset.approve(target, amount)`
///           immediately before the protocol call, then resets to 0 again afterwards.
///           This handles tokens that revert on direct non-zero → non-zero approval
///           (notably USDT) and prevents any post-call residual allowance.
///
///         `amount` semantics:
///           Always denominated in UNDERLYING (the `asset`). Derived modules cast/encode
///           as required for their protocol's deposit ABI.
///
///         Ground-truth measurement:
///           `depositedAmount` is the decrease of `asset.balanceOf(safe)` across the call,
///           NOT the protocol's return value (which is missing or inconsistent across
///           Compound V3, Aave V3, ERC-4626, …). This catches any tokens that fail to move
///           or partial movements due to protocol pause / cap.
abstract contract BaseDepositModule is BaseRebalancerModule {
    /// @notice Emitted once per successful deposit.
    /// @param caller          Authorised caller (`rebalancerBot` or current Safe owner).
    /// @param requestedAmount Amount the caller asked to deposit, in underlying.
    /// @param depositedAmount Actual decrease of `asset.balanceOf(safe)` — ground truth.
    event DepositExecuted(address indexed caller, uint256 requestedAmount, uint256 depositedAmount);

    constructor(address safe_, address target_, address asset_, address rebalancerBot_)
        BaseRebalancerModule(safe_, target_, asset_, rebalancerBot_)
    {
        if (asset_ == address(0)) revert ZeroAddress();
    }

    /// @notice Deposit `amount` of the bound `asset` from the Safe into `target`.
    /// @return depositedAmount Decrease of `asset.balanceOf(safe)` after all calls settle.
    function deposit(uint256 amount) external returns (uint256 depositedAmount) {
        _checkAuthorized();
        if (amount == 0) revert ZeroAmount();
        if (_balanceOf(asset, safe) < amount) revert InsufficientBalance();

        uint256 preAssetBalance = _balanceOf(asset, safe);

        // USDT-safe: reset allowance to 0 before setting to `amount`.
        _drive(asset, abi.encodeCall(IERC20Min.approve, (target, 0)));
        _drive(asset, abi.encodeCall(IERC20Min.approve, (target, amount)));

        // Protocol-specific supply / deposit. Derived contract pins the recipient
        // (`onBehalfOf` / `dst` / `receiver`) to `safe` in calldata.
        _drive(target, _buildInnerCall(amount));

        // Defensive: re-zero allowance even if the inner call consumed it exactly.
        _drive(asset, abi.encodeCall(IERC20Min.approve, (target, 0)));

        uint256 postAssetBalance = _balanceOf(asset, safe);
        // Defence in depth: revert if the deposit didn't actually move the asset.
        if (postAssetBalance >= preAssetBalance) revert SafeCallFailed();
        depositedAmount = preAssetBalance - postAssetBalance;

        emit DepositExecuted(msg.sender, amount, depositedAmount);
    }

    /// @notice Derived-contract hook: build the protocol-specific supply / deposit call.
    /// @dev    The recipient parameter MUST be `safe`. The selector + recipient are
    ///         not derivable from `amount` — they are baked into the implementation.
    function _buildInnerCall(uint256 amount) internal view virtual returns (bytes memory);
}
