// SPDX-License-Identifier: MIT
pragma solidity 0.8.25;

import {Enum} from "safe-contracts/libraries/Enum.sol";
import {IModuleManager} from "safe-contracts/interfaces/IModuleManager.sol";
import {IOwnerManager} from "safe-contracts/interfaces/IOwnerManager.sol";

interface IERC20BalanceMin {
    function balanceOf(address account) external view returns (uint256);
}

/// @title BaseRebalancerModule
/// @notice Shared scaffolding for every Auto-Rebalancer per-Safe Safe v1.5
///         module. A concrete derived module is bound at construction to one
///         `(Safe, proxy, target, asset, rebalancerBot)` tuple.
///
///         - `safe`: the user's Safe driving the call.
///         - `proxy`: the singleton execution proxy (e.g. Erc4626Proxy).
///         - `target`: the underlying protocol contract (e.g. a specific
///           MetaMorpho vault, an Aave V3 Pool, a Comet market) — passed by
///           the module to the proxy at call time so the proxy can apply its
///           whitelist + protocol-specific routing.
///         - `asset`: the ERC-20 underlying handled by this module.
///         - `rebalancerBot`: the off-chain executor key (immutable).
///
///         Authorization: `msg.sender == rebalancerBot` OR
///         `IOwnerManager(safe).isOwner(msg.sender)`. Owner rotations
///         propagate via the live `isOwner` lookup.
///
///         Reentrancy: a single-slot guard private to the module. The Proxy
///         has its own OZ ReentrancyGuard; both apply.
abstract contract BaseRebalancerModule {
    address public immutable safe;
    address public immutable proxy;
    address public immutable target;
    address public immutable asset;
    address public immutable rebalancerBot;

    uint256 private _reentrancyStatus = 1;

    error NotAuthorized(address caller);
    error ZeroAddress();
    error ZeroAmount();
    error SafeCallFailed();
    error InsufficientBalance();
    error Reentered();

    constructor(address safe_, address proxy_, address target_, address asset_, address rebalancerBot_) {
        if (safe_ == address(0) || proxy_ == address(0) || target_ == address(0) || rebalancerBot_ == address(0)) {
            revert ZeroAddress();
        }
        safe = safe_;
        proxy = proxy_;
        target = target_;
        asset = asset_;
        rebalancerBot = rebalancerBot_;
    }

    function _checkAuthorized() internal view {
        if (msg.sender != rebalancerBot && !IOwnerManager(safe).isOwner(msg.sender)) {
            revert NotAuthorized(msg.sender);
        }
    }

    modifier nonReentrant() {
        if (_reentrancyStatus != 1) revert Reentered();
        _reentrancyStatus = 2;
        _;
        _reentrancyStatus = 1;
    }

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

    function _drive(address to, bytes memory data) internal {
        _drive(to, 0, data);
    }

    function _balanceOf(address token, address account) internal view returns (uint256) {
        return IERC20BalanceMin(token).balanceOf(account);
    }
}
