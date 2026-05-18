// SPDX-License-Identifier: MIT
pragma solidity 0.8.25;

import {BaseRebalancerModule} from "../base/BaseRebalancerModule.sol";
import {IMaplePool} from "../interfaces/IMaplePool.sol";

/// @title MapleRequestRedeemModule
/// @notice Step 1 of the Maple withdrawal flow: `Pool.requestRedeem(shares, owner=safe)`.
///         The shares are transferred from the Safe to the WithdrawalManagerQueue.
///         The pool delegate later calls `processRedemptions` (off-chain) to make the
///         redemption claimable.
///
///         Pool delegate must have set `setManualWithdrawal(safe, true)` for the
///         second-step `MapleRedeemModule.redeem(shares)` to succeed; otherwise
///         `processRedemptions` will directly send assets in automatic mode.
contract MapleRequestRedeemModule is BaseRebalancerModule {
    event MapleRedeemRequested(address indexed caller, uint256 shares, uint256 escrowShares);

    constructor(address safe_, address maplePool_, address asset_, address rebalancerBot_)
        BaseRebalancerModule(safe_, maplePool_, asset_, rebalancerBot_)
    {
        if (asset_ == address(0)) revert ZeroAddress();
    }

    /// @notice Request redemption of `shares` from the bound Maple pool, owner = Safe.
    /// @param  shares Pool shares to enqueue. `type(uint256).max` → all Safe-held shares.
    /// @return escrowShares Shares actually escrowed in the queue.
    function requestRedeem(uint256 shares) external returns (uint256 escrowShares) {
        _checkAuthorized();
        if (shares == 0) revert ZeroAmount();

        uint256 actualShares = shares == type(uint256).max ? IMaplePool(target).balanceOf(safe) : shares;
        if (actualShares == 0) revert InsufficientBalance();

        uint256 sharesBefore = IMaplePool(target).balanceOf(safe);
        _drive(target, abi.encodeCall(IMaplePool.requestRedeem, (actualShares, safe)));
        uint256 sharesAfter = IMaplePool(target).balanceOf(safe);

        if (sharesBefore < sharesAfter) revert SafeCallFailed();
        escrowShares = sharesBefore - sharesAfter;

        emit MapleRedeemRequested(msg.sender, actualShares, escrowShares);
    }

    function innerSelector() external pure returns (bytes4) {
        return IMaplePool.requestRedeem.selector;
    }
}
