// SPDX-License-Identifier: MIT
pragma solidity 0.8.25;

import {BaseRebalancerModule} from "./BaseRebalancerModule.sol";
import {Erc4626Proxy} from "../proxies/Erc4626Proxy.sol";

interface IERC20Min {
    function approve(address, uint256) external returns (bool);
}

/// @title Erc4626DepositModule
/// @notice Generic ERC-4626 deposit module that forwards via `Erc4626Proxy`.
///         Used by per-protocol named subclasses for audit/runbook clarity
///         (see `src/{sky,spark,fluid,morpho,maple,ethena}/…`).
contract Erc4626DepositModule is BaseRebalancerModule {
    constructor(address safe_, address proxy_, address vault_, address asset_, address rebalancerBot_)
        BaseRebalancerModule(safe_, proxy_, vault_, asset_, rebalancerBot_)
    {
        if (asset_ == address(0)) revert ZeroAddress();
    }

    event DepositForwarded(address indexed caller, uint256 amount, uint256 sharesMinted);

    function deposit(uint256 amount) external nonReentrant returns (uint256 sharesMinted) {
        _checkAuthorized();
        if (amount == 0) revert ZeroAmount();
        if (_balanceOf(asset, safe) < amount) revert InsufficientBalance();

        _drive(asset, abi.encodeCall(IERC20Min.approve, (proxy, 0)));
        _drive(asset, abi.encodeCall(IERC20Min.approve, (proxy, amount)));
        _drive(proxy, abi.encodeCall(Erc4626Proxy.deposit, (asset, target, amount)));
        _drive(asset, abi.encodeCall(IERC20Min.approve, (proxy, 0)));

        sharesMinted = _balanceOf(target, safe);
        emit DepositForwarded(msg.sender, amount, sharesMinted);
    }
}
