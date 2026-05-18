// SPDX-License-Identifier: MIT
pragma solidity 0.8.25;

import {BaseRebalancerModule} from "./BaseRebalancerModule.sol";

/// @title BaseWithdrawalModule
/// @notice Abstract base for protocol-withdrawal modules that move an ERC-20 asset
///         from a yield venue back into the Safe.
///
///         `amount` semantics:
///           Protocol-specific. For Aave V3 / Sparklend / Compound V3 it is in
///           UNDERLYING. For ERC-4626 redeem-style modules it is in SHARES. In all
///           cases `type(uint256).max` means "withdraw everything".
///
///         Ground-truth measurement:
///           `withdrawnAmount` is the increase of `asset.balanceOf(safe)` across the
///           call, NOT the protocol's return value (missing on Compound V3
///           `withdrawTo`, rounding-sensitive on Aave V3 / ERC-4626).
abstract contract BaseWithdrawalModule is BaseRebalancerModule {
    /// @notice Emitted once per successful withdrawal.
    /// @param caller          Authorised caller (`rebalancerBot` or current Safe owner).
    /// @param requestedAmount Caller's request (`type(uint256).max` for full).
    /// @param withdrawnAmount Actual increase of `asset.balanceOf(safe)` — ground truth.
    event WithdrawalExecuted(address indexed caller, uint256 requestedAmount, uint256 withdrawnAmount);

    constructor(address safe_, address target_, address asset_, address rebalancerBot_)
        BaseRebalancerModule(safe_, target_, asset_, rebalancerBot_)
    {
        if (asset_ == address(0)) revert ZeroAddress();
    }

    /// @notice Withdraw from the bound protocol back to the Safe.
    /// @return withdrawnAmount Increase of `asset.balanceOf(safe)` (in underlying).
    function withdraw(uint256 amount) external returns (uint256 withdrawnAmount) {
        return _executeWithdrawal(amount);
    }

    /// @notice Convenience for max withdrawal.
    function withdrawAll() external returns (uint256 withdrawnAmount) {
        return _executeWithdrawal(type(uint256).max);
    }

    function _executeWithdrawal(uint256 amount) internal returns (uint256 withdrawnAmount) {
        _checkAuthorized();
        if (amount == 0) revert ZeroAmount();

        uint256 preAssetBalance = _balanceOf(asset, safe);

        // Protocol-specific withdraw / redeem. Derived contract pins the recipient
        // (`to` / `receiver` / `owner` / `dst`) to `safe` in calldata.
        _drive(target, _buildInnerCall(amount));

        uint256 postAssetBalance = _balanceOf(asset, safe);
        if (postAssetBalance < preAssetBalance) revert SafeCallFailed();
        withdrawnAmount = postAssetBalance - preAssetBalance;

        emit WithdrawalExecuted(msg.sender, amount, withdrawnAmount);
    }

    /// @notice Derived-contract hook: build the protocol-specific withdraw / redeem call.
    function _buildInnerCall(uint256 amount) internal view virtual returns (bytes memory);
}
