// SPDX-License-Identifier: MIT
pragma solidity 0.8.25;

import {BaseRebalancerModule} from "../base/BaseRebalancerModule.sol";
import {IStakedUSDe} from "../interfaces/IEthena.sol";

/// @title EthenaSUSDeCooldownModule
/// @notice Step 1 of the Ethena withdrawal (when `cooldownDuration > 0`):
///         call `cooldownShares(shares)` on sUSDe. Shares are burned from the Safe and
///         the USDe is moved into Ethena's USDeSilo, claimable to the Safe by
///         `EthenaSUSDeUnstakeModule.unstake()` after the cooldown elapses.
///
///         Pinning: the cooldown is opened against `msg.sender == safe`, and `unstake`'s
///         receiver is constrained to the Safe by `EthenaSUSDeUnstakeModule`.
contract EthenaSUSDeCooldownModule is BaseRebalancerModule {
    event SUSDeCooldownInitiated(address indexed caller, uint256 shares, uint256 assets);

    constructor(address safe_, address sUsde_, address usde_, address rebalancerBot_)
        BaseRebalancerModule(safe_, sUsde_, usde_, rebalancerBot_)
    {
        if (usde_ == address(0)) revert ZeroAddress();
    }

    /// @notice Initiate cooldown for `shares` sUSDe owned by the Safe.
    /// @param  shares Amount in SHARES. `type(uint256).max` → all Safe-held sUSDe shares.
    /// @return assets Estimated USDe assets that will be claimable post-cooldown.
    function cooldown(uint256 shares) external returns (uint256 assets) {
        _checkAuthorized();
        if (shares == 0) revert ZeroAmount();

        uint256 actualShares = shares == type(uint256).max ? IStakedUSDe(target).balanceOf(safe) : shares;
        if (actualShares == 0) revert InsufficientBalance();

        uint256 sharesBefore = IStakedUSDe(target).balanceOf(safe);
        _drive(target, abi.encodeCall(IStakedUSDe.cooldownShares, (actualShares)));
        uint256 sharesAfter = IStakedUSDe(target).balanceOf(safe);

        if (sharesBefore <= sharesAfter) revert SafeCallFailed();

        (, uint152 underlying) = IStakedUSDe(target).cooldowns(safe);
        assets = uint256(underlying);

        emit SUSDeCooldownInitiated(msg.sender, actualShares, assets);
    }

    function innerSelector() external pure returns (bytes4) {
        return IStakedUSDe.cooldownShares.selector;
    }
}
