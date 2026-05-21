// SPDX-License-Identifier: MIT
pragma solidity 0.8.25;

import {BaseRebalancerModule} from "../base/BaseRebalancerModule.sol";
import {AaveV3Proxy} from "../proxies/AaveV3Proxy.sol";

interface IERC20Min {
    function approve(address, uint256) external returns (bool);
}

/// @title AaveV3WithdrawalModule
/// @notice Thin Safe v1.5 module: approve aTokens to AaveV3Proxy and call
///         AaveV3Proxy.withdraw to pull underlying back to the Safe.
contract AaveV3WithdrawalModule is BaseRebalancerModule {
    constructor(address safe_, address proxy_, address pool_, address asset_, address rebalancerBot_)
        BaseRebalancerModule(safe_, proxy_, pool_, asset_, rebalancerBot_)
    {
        if (asset_ == address(0)) revert ZeroAddress();
    }

    event WithdrawalForwarded(address indexed caller, uint256 amount, uint256 underlyingWithdrawn);

    function withdraw(uint256 amount) external nonReentrant returns (uint256 underlyingWithdrawn) {
        return _withdraw(amount);
    }

    function withdrawAll() external nonReentrant returns (uint256 underlyingWithdrawn) {
        return _withdraw(type(uint256).max);
    }

    function _withdraw(uint256 amount) internal returns (uint256 underlyingWithdrawn) {
        _checkAuthorized();
        if (amount == 0) revert ZeroAmount();

        address aToken = AaveV3Proxy(proxy).getAToken(asset, target);
        uint256 aTokensHeld = _balanceOf(aToken, safe);
        uint256 aTokensToApprove = amount == type(uint256).max ? aTokensHeld : amount;
        if (aTokensToApprove == 0) revert InsufficientBalance();

        uint256 assetBefore = _balanceOf(asset, safe);

        // USDT-safe: not strictly needed for aTokens but defence in depth.
        _drive(aToken, abi.encodeCall(IERC20Min.approve, (proxy, 0)));
        _drive(aToken, abi.encodeCall(IERC20Min.approve, (proxy, aTokensToApprove)));
        _drive(proxy, abi.encodeCall(AaveV3Proxy.withdraw, (asset, target, amount)));
        _drive(aToken, abi.encodeCall(IERC20Min.approve, (proxy, 0)));

        uint256 assetAfter = _balanceOf(asset, safe);
        underlyingWithdrawn = assetAfter - assetBefore;
        emit WithdrawalForwarded(msg.sender, amount, underlyingWithdrawn);
    }
}
