// SPDX-License-Identifier: MIT
pragma solidity 0.8.25;

import {Enum} from "safe-contracts/libraries/Enum.sol";
import {IModuleManager} from "safe-contracts/interfaces/IModuleManager.sol";
import {IOwnerManager} from "safe-contracts/interfaces/IOwnerManager.sol";

interface IERC20BalanceMin {
    function balanceOf(address account) external view returns (uint256);
}

/// @title BaseRebalancerModule
/// @notice Shared scaffolding for every Auto-Rebalancer Safe v1.5 module.
///         A concrete module is bound at construction to one
///         `(Safe, target, asset, rebalancerBot)` tuple and exposes ONE entry function.
///         The Safe itself is the share / aToken / underlying holder; funds never sit in
///         the module.
///
///         Authorization model:
///           A call to the module's entry function is permitted when
///           `msg.sender == rebalancerBot` (the off-chain executor)
///           OR `IOwnerManager(safe).isOwner(msg.sender)` (manual fallback by an owner).
///           Owner rotations on the Safe are picked up automatically because the lookup
///           is a live `isOwner` read.
///
///         Hardcoded invariants every concrete module inherits and cannot violate:
///           - operation = Call (no DelegateCall)
///           - target of every Safe-driven call is one of the immutable addresses
///             stored at construction (`target` or `asset`)
///           - recipient parameters in protocol calldata are pinned to `safe`
///           - withdrawn / deposited amount is measured by `balanceOf` delta
///             — ground truth across all protocols, including ones that omit return data
///           - no DelegateCall, no MultiSend, no fallback-handler manipulation,
///             no Safe management (owners, threshold, modules, guards) is reachable.
///
///         These properties hold regardless of `_buildInnerCall` correctness, because
///         the inner call target and recipient are constants from the module's
///         storage, not derived from caller-provided input.
abstract contract BaseRebalancerModule {
    /// @notice The Safe whose `execTransactionFromModule` this module drives.
    address public immutable safe;

    /// @notice The protocol contract this module is bound to (Aave Pool, Comet,
    ///         ERC-4626 vault, Maple pool, Lido WithdrawalQueue, etc.).
    address public immutable target;

    /// @notice The underlying ERC-20 asset moved by this module. For native-ETH paths
    ///         (Lido staking) this is the wstETH-equivalent receipt token for delta
    ///         measurement, or address(0) where measurement is via the Safe's native ETH balance.
    address public immutable asset;

    /// @notice The off-chain executor authorised to invoke the module's entry function.
    ///         Stored as immutable to make the trust assumption explicit and revocable
    ///         (revocation = `disableModule` on the Safe via 1-of-N owner action).
    address public immutable rebalancerBot;

    error NotAuthorized(address caller);
    error ZeroAddress();
    error ZeroAmount();
    error SafeCallFailed();
    error InsufficientBalance();

    constructor(address safe_, address target_, address asset_, address rebalancerBot_) {
        if (safe_ == address(0) || target_ == address(0) || rebalancerBot_ == address(0)) revert ZeroAddress();
        // `asset_` is allowed to be zero only for paths that measure ETH balance.
        safe = safe_;
        target = target_;
        asset = asset_;
        rebalancerBot = rebalancerBot_;
    }

    // ----------------------------------------------------------
    // Authorization
    // ----------------------------------------------------------

    function _checkAuthorized() internal view {
        if (msg.sender != rebalancerBot && !IOwnerManager(safe).isOwner(msg.sender)) {
            revert NotAuthorized(msg.sender);
        }
    }

    // ----------------------------------------------------------
    // Safe execution helper
    // ----------------------------------------------------------

    /// @notice Drive the Safe to execute `data` against `to` with `value` wei attached.
    ///         Bubbles the inner revert reason if the call fails.
    function _drive(address to, uint256 value, bytes memory data) internal {
        (bool ok, bytes memory ret) =
            IModuleManager(safe).execTransactionFromModuleReturnData(to, value, data, Enum.Operation.Call);
        if (!ok) {
            if (ret.length == 0) revert SafeCallFailed();
            assembly ("memory-safe") {
                revert(add(ret, 0x20), mload(ret))
            }
        }
    }

    /// @notice Short-hand for `_drive(to, 0, data)`.
    function _drive(address to, bytes memory data) internal {
        _drive(to, 0, data);
    }

    // ----------------------------------------------------------
    // Balance read helper
    // ----------------------------------------------------------

    function _balanceOf(address token, address account) internal view returns (uint256) {
        return IERC20BalanceMin(token).balanceOf(account);
    }
}
