// SPDX-License-Identifier: MIT
pragma solidity 0.8.25;

import {SafeERC20} from "@openzeppelin/contracts/token/ERC20/utils/SafeERC20.sol";
import {IERC20} from "@openzeppelin/contracts/token/ERC20/IERC20.sol";

import {BaseProxy} from "./BaseProxy.sol";
import {BaseProxyErrors} from "./BaseProxyErrors.sol";
import {BaseProxyEvents} from "./BaseProxyEvents.sol";
import {IMaplePool} from "../interfaces/IMaplePool.sol";

/// @title MapleRedemptionProxy
/// @notice Singleton proxy for the Maple withdrawal queue.
///
///         Maple pools are ERC-4626 vaults with a FIFO `WithdrawalManagerQueue`.
///         Withdrawal lifecycle for "manual" mode (which the Auto-Rebalancer
///         uses):
///           1. `requestRedeem(shares, owner)` — owner-initiated.
///              The owner's shares are transferred to the WithdrawalManager
///              queue.
///           2. Pool delegate (off-chain Maple operator) calls
///              `processRedemptions` on the queue, which records
///              `manualSharesAvailable[owner]`.
///           3. `redeem(shares, receiver, owner)` — owner-initiated.
///              Underlying is sent to `receiver`.
///
///         Deposits are handled by the generic `Erc4626Proxy` (Maple Pools
///         implement `deposit(assets, receiver)` verbatim).
///
///         The Maple Pool requires `(pool, lender)` permission to be set in
///         the PoolPermissionManager — this is an off-chain governance step
///         orthogonal to the proxy's whitelist.
contract MapleRedemptionProxy is BaseProxy {
    using SafeERC20 for IERC20;

    constructor(address admin_, address initialFeeRecipient_, string memory version_)
        BaseProxy(admin_, initialFeeRecipient_, version_)
    {}

    function _verifyAssetTargetBinding(address asset, address target) internal view override {
        if (IMaplePool(target).asset() != asset) revert BaseProxyErrors.BaseProxy_AssetMismatch();
    }

    // ----------------------------------------------------------
    // Step 1 — requestRedeem
    // ----------------------------------------------------------

    /// @notice Enqueue a redemption of `shares` from the bound `pool`.
    ///         Caller MUST have approved this proxy for the pool's share token.
    function requestRedeem(address asset, address pool, uint256 shares)
        external
        whenNotPaused
        nonReentrant
        returns (uint256 escrowShares)
    {
        if (shares == 0) revert BaseProxyErrors.BaseProxy_ZeroShares();
        _requireWhitelisted(asset, pool);

        // Pull shares from caller into the proxy.
        IERC20(pool).safeTransferFrom(msg.sender, address(this), shares);

        // requestRedeem(shares, owner = address(this)) — the Maple pool
        // moves the proxy's shares into the queue, and from then on the
        // queue is keyed by the proxy. Process + redeem MUST also be called
        // by/through this proxy.
        //
        // NOTE: this design intentionally trades the "queue is per-Safe"
        // property for "proxy handles the queue centrally". A future revision
        // could explore Maple's owner = caller variant.
        escrowShares = IMaplePool(pool).requestRedeem(shares, address(this));

        emit BaseProxyEvents.RequestRedeem(msg.sender, pool, shares, escrowShares, 0);
    }

    /// @notice Cancel a pending request; returns pool shares to the caller.
    function removeShares(address asset, address pool, uint256 shares)
        external
        whenNotPaused
        nonReentrant
        returns (uint256 sharesReturned)
    {
        if (shares == 0) revert BaseProxyErrors.BaseProxy_ZeroShares();
        _requireWhitelisted(asset, pool);

        sharesReturned = IMaplePool(pool).removeShares(shares, address(this));
        IERC20(pool).safeTransfer(msg.sender, sharesReturned);

        emit BaseProxyEvents.RemoveShares(msg.sender, pool, shares, sharesReturned);
    }

    // ----------------------------------------------------------
    // Step 3 — redeem (after pool delegate processes)
    // ----------------------------------------------------------

    /// @notice After the pool delegate calls `processRedemptions(shares)` on
    ///         the WithdrawalManager (recording `manualSharesAvailable[this]`),
    ///         redeem the proxy's share allocation for underlying and send
    ///         underlying to `msg.sender`.
    function redeem(address asset, address pool, uint256 shares)
        external
        whenNotPaused
        nonReentrant
        returns (uint256 assetsReturned)
    {
        if (shares == 0) revert BaseProxyErrors.BaseProxy_ZeroShares();
        _requireWhitelisted(asset, pool);

        uint256 before_ = IERC20(asset).balanceOf(address(this));
        assetsReturned = IMaplePool(pool).redeem(shares, address(this), address(this));
        uint256 afterBal = IERC20(asset).balanceOf(address(this));
        uint256 delta = afterBal - before_;
        if (delta < assetsReturned) assetsReturned = delta;

        IERC20(asset).safeTransfer(msg.sender, assetsReturned);

        emit BaseProxyEvents.Withdraw(msg.sender, pool, asset, assetsReturned, shares);
    }
}
