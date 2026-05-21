// SPDX-License-Identifier: MIT
pragma solidity 0.8.25;

import {BaseRebalancerModule} from "./BaseRebalancerModule.sol";
import {Erc4626Proxy} from "../proxies/Erc4626Proxy.sol";

interface IERC20Min {
    function approve(address, uint256) external returns (bool);
}

/// @title Erc4626ReallocateModule
/// @notice Atomically rebalance between two whitelisted ERC-4626 vaults sharing
///         the same `asset`, using `Erc4626Proxy.reallocate`. This is the only
///         module that triggers the proxy's routing fee — matching Rosetta's
///         MorphoProxy economic model.
///
///         The module is bound to (Safe, Proxy, asset, rebalancerBot). The
///         `fromVault` / `toVault` are arguments at call time so the bot can
///         rebalance between any two pre-whitelisted vaults of the same asset.
contract Erc4626ReallocateModule is BaseRebalancerModule {
    /// @dev `target` is unused here; we pass `address(this)` to the base so
    ///      its zero check passes. The actual targets come at call time.
    constructor(address safe_, address proxy_, address asset_, address rebalancerBot_)
        BaseRebalancerModule(safe_, proxy_, address(this), asset_, rebalancerBot_)
    {
        if (asset_ == address(0)) revert ZeroAddress();
    }

    event ReallocateForwarded(
        address indexed caller,
        address indexed fromVault,
        address indexed toVault,
        uint256 sharesIn,
        uint256 newAssetsToDeposit,
        uint256 newShares
    );

    function reallocate(address fromVault, address toVault, uint256 sharesIn, uint256 newAssetsToDeposit)
        external
        nonReentrant
        returns (uint256 newShares)
    {
        _checkAuthorized();
        if (sharesIn == 0) revert ZeroAmount();
        if (fromVault == address(0) || toVault == address(0)) revert ZeroAddress();

        // Approve proxy on fromVault shares.
        _drive(fromVault, abi.encodeCall(IERC20Min.approve, (proxy, 0)));
        _drive(fromVault, abi.encodeCall(IERC20Min.approve, (proxy, sharesIn)));

        // Optionally pre-approve asset for top-up.
        if (newAssetsToDeposit > 0) {
            _drive(asset, abi.encodeCall(IERC20Min.approve, (proxy, 0)));
            _drive(asset, abi.encodeCall(IERC20Min.approve, (proxy, newAssetsToDeposit)));
        }

        _drive(proxy, abi.encodeCall(Erc4626Proxy.reallocate, (asset, fromVault, toVault, sharesIn, newAssetsToDeposit)));

        _drive(fromVault, abi.encodeCall(IERC20Min.approve, (proxy, 0)));
        if (newAssetsToDeposit > 0) {
            _drive(asset, abi.encodeCall(IERC20Min.approve, (proxy, 0)));
        }

        // Ground-truth: Safe's balance of toVault shares.
        newShares = _balanceOf(toVault, safe);
        emit ReallocateForwarded(msg.sender, fromVault, toVault, sharesIn, newAssetsToDeposit, newShares);
    }
}
