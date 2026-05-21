// SPDX-License-Identifier: MIT
pragma solidity 0.8.25;

import {BaseRebalancerModule} from "../base/BaseRebalancerModule.sol";
import {CompoundV3Proxy} from "../proxies/CompoundV3Proxy.sol";

interface ICometAllow {
    function allow(address manager, bool isAllowed) external;
    function isAllowed(address owner, address manager) external view returns (bool);
}

/// @title CompoundV3WithdrawalModule
/// @notice Forwards Compound V3 withdrawals via CompoundV3Proxy using Comet's
///         `allow` + `withdrawFrom` pattern.
///
///         At first use, the module drives the Safe to call
///         `Comet.allow(proxy, true)` so the Proxy can invoke
///         `withdrawFrom(Safe, Safe, asset, amount)` on subsequent calls.
contract CompoundV3WithdrawalModule is BaseRebalancerModule {
    constructor(address safe_, address proxy_, address comet_, address asset_, address rebalancerBot_)
        BaseRebalancerModule(safe_, proxy_, comet_, asset_, rebalancerBot_)
    {
        if (asset_ == address(0)) revert ZeroAddress();
    }

    event WithdrawalForwarded(address indexed caller, uint256 amount, uint256 underlyingWithdrawn);

    function ensureProxyAllowance() public {
        if (!ICometAllow(target).isAllowed(safe, proxy)) {
            _drive(target, abi.encodeCall(ICometAllow.allow, (proxy, true)));
        }
    }

    function withdraw(uint256 amount) external nonReentrant returns (uint256 underlyingWithdrawn) {
        _checkAuthorized();
        if (amount == 0) revert ZeroAmount();

        ensureProxyAllowance();

        uint256 assetBefore = _balanceOf(asset, safe);
        _drive(proxy, abi.encodeCall(CompoundV3Proxy.withdraw, (asset, target, amount)));
        uint256 assetAfter = _balanceOf(asset, safe);
        underlyingWithdrawn = assetAfter - assetBefore;

        emit WithdrawalForwarded(msg.sender, amount, underlyingWithdrawn);
    }
}
