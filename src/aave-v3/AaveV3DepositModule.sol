// SPDX-License-Identifier: MIT
pragma solidity 0.8.25;

import {BaseRebalancerModule} from "../base/BaseRebalancerModule.sol";
import {AaveV3Proxy} from "../proxies/AaveV3Proxy.sol";

interface IERC20Min {
    function approve(address, uint256) external returns (bool);
}

/// @title AaveV3DepositModule
/// @notice Thin Safe v1.5 module that forwards Aave V3 / Sparklend deposits
///         through the singleton `AaveV3Proxy`. `target` is the Aave V3 (or
///         Sparklend) Pool address, supplied to the proxy at call time.
contract AaveV3DepositModule is BaseRebalancerModule {
    constructor(address safe_, address proxy_, address pool_, address asset_, address rebalancerBot_)
        BaseRebalancerModule(safe_, proxy_, pool_, asset_, rebalancerBot_)
    {
        if (asset_ == address(0)) revert ZeroAddress();
    }

    event DepositForwarded(address indexed caller, uint256 amount, uint256 aTokensMinted);

    function deposit(uint256 amount) external nonReentrant returns (uint256 aTokensMinted) {
        _checkAuthorized();
        if (amount == 0) revert ZeroAmount();
        if (_balanceOf(asset, safe) < amount) revert InsufficientBalance();

        // USDT-safe: reset → set.
        _drive(asset, abi.encodeCall(IERC20Min.approve, (proxy, 0)));
        _drive(asset, abi.encodeCall(IERC20Min.approve, (proxy, amount)));
        _drive(proxy, abi.encodeCall(AaveV3Proxy.deposit, (asset, target, amount)));
        _drive(asset, abi.encodeCall(IERC20Min.approve, (proxy, 0)));

        // Ground-truth read: aTokens held by Safe.
        address aToken = AaveV3Proxy(proxy).getAToken(asset, target);
        aTokensMinted = _balanceOf(aToken, safe);

        emit DepositForwarded(msg.sender, amount, aTokensMinted);
    }
}
