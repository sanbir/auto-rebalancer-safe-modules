// SPDX-License-Identifier: MIT
pragma solidity 0.8.25;

import {BaseRebalancerModule} from "../base/BaseRebalancerModule.sol";
import {IStakedUSDe} from "../interfaces/IEthena.sol";

/// @title EthenaSUSDeCooldownModule
/// @notice Direct-from-Safe: `sUSDe.cooldownShares(shares)`. Cannot be
///         proxied because sUSDe.cooldowns[] is keyed by msg.sender and a
///         singleton proxy would commingle every user's cooldown state.
///
///         `proxy` immutable is set to sUSDe for interface symmetry.
contract EthenaSUSDeCooldownModule is BaseRebalancerModule {
    constructor(address safe_, address sUsde_, address usde_, address rebalancerBot_)
        BaseRebalancerModule(safe_, sUsde_, sUsde_, usde_, rebalancerBot_)
    {
        if (usde_ == address(0)) revert ZeroAddress();
    }

    event CooldownInitiated(address indexed caller, uint256 shares);

    function cooldown(uint256 shares) external nonReentrant {
        _checkAuthorized();
        if (shares == 0) revert ZeroAmount();

        uint256 actualShares = shares == type(uint256).max ? IStakedUSDe(target).balanceOf(safe) : shares;
        if (actualShares == 0) revert InsufficientBalance();

        _drive(target, abi.encodeCall(IStakedUSDe.cooldownShares, (actualShares)));
        emit CooldownInitiated(msg.sender, actualShares);
    }
}
