// SPDX-License-Identifier: MIT
pragma solidity 0.8.25;

import {BaseRebalancerModule} from "../base/BaseRebalancerModule.sol";
import {MapleRedemptionProxy} from "../proxies/MapleRedemptionProxy.sol";

/// @title MapleRedeemModule
/// @notice After Maple pool delegate calls `processRedemptions` on the
///         WithdrawalManagerQueue against the MapleRedemptionProxy, this
///         module redeems the queued shares for underlying.
contract MapleRedeemModule is BaseRebalancerModule {
    constructor(address safe_, address proxy_, address pool_, address asset_, address rebalancerBot_)
        BaseRebalancerModule(safe_, proxy_, pool_, asset_, rebalancerBot_)
    {
        if (asset_ == address(0)) revert ZeroAddress();
    }

    event RedeemForwarded(address indexed caller, uint256 shares, uint256 assetsReturned);

    function redeem(uint256 shares) external nonReentrant returns (uint256 assetsReturned) {
        _checkAuthorized();
        if (shares == 0) revert ZeroAmount();

        uint256 assetBefore = _balanceOf(asset, safe);
        _drive(proxy, abi.encodeCall(MapleRedemptionProxy.redeem, (asset, target, shares)));
        uint256 assetAfter = _balanceOf(asset, safe);
        assetsReturned = assetAfter - assetBefore;
        emit RedeemForwarded(msg.sender, shares, assetsReturned);
    }
}
