// SPDX-License-Identifier: MIT
pragma solidity 0.8.25;

import {BaseRebalancerModule} from "../base/BaseRebalancerModule.sol";
import {MapleRedemptionProxy} from "../proxies/MapleRedemptionProxy.sol";

interface IERC20Min {
    function approve(address, uint256) external returns (bool);
}

contract MapleRequestRedeemModule is BaseRebalancerModule {
    constructor(address safe_, address proxy_, address pool_, address asset_, address rebalancerBot_)
        BaseRebalancerModule(safe_, proxy_, pool_, asset_, rebalancerBot_)
    {
        if (asset_ == address(0)) revert ZeroAddress();
    }

    event RequestRedeemForwarded(address indexed caller, uint256 shares, uint256 escrowShares);

    function requestRedeem(uint256 shares) external nonReentrant returns (uint256 escrowShares) {
        _checkAuthorized();
        if (shares == 0) revert ZeroAmount();

        _drive(target, abi.encodeCall(IERC20Min.approve, (proxy, 0)));
        _drive(target, abi.encodeCall(IERC20Min.approve, (proxy, shares)));
        _drive(proxy, abi.encodeCall(MapleRedemptionProxy.requestRedeem, (asset, target, shares)));
        _drive(target, abi.encodeCall(IERC20Min.approve, (proxy, 0)));

        // We can't directly read escrowShares (it's the function return);
        // emit the request amount instead.
        escrowShares = shares;
        emit RequestRedeemForwarded(msg.sender, shares, escrowShares);
    }
}
