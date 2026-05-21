// SPDX-License-Identifier: MIT
pragma solidity 0.8.25;

import {BaseRebalancerModule} from "../base/BaseRebalancerModule.sol";
import {CompoundV3Proxy} from "../proxies/CompoundV3Proxy.sol";

interface IERC20Min {
    function approve(address, uint256) external returns (bool);
}

/// @title CompoundV3DepositModule
/// @notice Forwards Compound V3 supplies via CompoundV3Proxy. `target` is the
///         Comet market address (cUSDCv3, cUSDTv3, …).
contract CompoundV3DepositModule is BaseRebalancerModule {
    constructor(address safe_, address proxy_, address comet_, address asset_, address rebalancerBot_)
        BaseRebalancerModule(safe_, proxy_, comet_, asset_, rebalancerBot_)
    {
        if (asset_ == address(0)) revert ZeroAddress();
    }

    event DepositForwarded(address indexed caller, uint256 amount, uint256 cometCredited);

    function deposit(uint256 amount) external nonReentrant returns (uint256 cometCredited) {
        _checkAuthorized();
        if (amount == 0) revert ZeroAmount();
        if (_balanceOf(asset, safe) < amount) revert InsufficientBalance();

        _drive(asset, abi.encodeCall(IERC20Min.approve, (proxy, 0)));
        _drive(asset, abi.encodeCall(IERC20Min.approve, (proxy, amount)));
        _drive(proxy, abi.encodeCall(CompoundV3Proxy.deposit, (asset, target, amount)));
        _drive(asset, abi.encodeCall(IERC20Min.approve, (proxy, 0)));

        cometCredited = _balanceOf(target, safe);
        emit DepositForwarded(msg.sender, amount, cometCredited);
    }
}
