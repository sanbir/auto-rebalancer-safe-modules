// SPDX-License-Identifier: MIT
pragma solidity 0.8.25;

import {SafeERC20} from "@openzeppelin/contracts/token/ERC20/utils/SafeERC20.sol";
import {IERC20} from "@openzeppelin/contracts/token/ERC20/IERC20.sol";

import {BaseProxy} from "./BaseProxy.sol";
import {BaseProxyErrors} from "./BaseProxyErrors.sol";
import {BaseProxyEvents} from "./BaseProxyEvents.sol";

interface IComet {
    function supplyTo(address dst, address asset, uint256 amount) external;
    function withdrawFrom(address src, address to, address asset, uint256 amount) external;
    function isAllowed(address owner, address manager) external view returns (bool);
    function baseToken() external view returns (address);
    function balanceOf(address) external view returns (uint256);
}

/// @title CompoundV3Proxy
/// @notice Singleton proxy for Compound V3 Comet markets.
///         Whitelisted `(asset, comet)` pairs are deposit/withdraw routes.
///
///         Deposit flow:
///           Safe.approve(this, amount); Safe→Proxy.deposit(asset, comet, amount).
///           Proxy pulls asset from Safe, supplyTo(Safe, asset, amount) on Comet.
///           Comet credits Safe directly.
///
///         Withdraw flow:
///           Prerequisite (one-time per Safe per Comet): Safe→Comet.allow(this, true).
///           Safe→Proxy.withdraw(asset, comet, amount).
///           Proxy calls Comet.withdrawFrom(Safe, Safe, asset, amount). Comet sends
///           underlying to Safe.
contract CompoundV3Proxy is BaseProxy {
    using SafeERC20 for IERC20;

    constructor(address admin_, address initialFeeRecipient_, string memory version_)
        BaseProxy(admin_, initialFeeRecipient_, version_)
    {}

    function _verifyAssetTargetBinding(address asset, address target) internal view override {
        if (IComet(target).baseToken() != asset) revert BaseProxyErrors.BaseProxy_AssetMismatch();
    }

    function deposit(address asset, address comet, uint256 amount)
        external
        whenNotPaused
        nonReentrant
        returns (uint256 cometCredited)
    {
        if (amount == 0) revert BaseProxyErrors.BaseProxy_ZeroAmount();
        _requireWhitelisted(asset, comet);
        _enforceSameBlockGuard(asset, msg.sender);

        uint256 before_ = IComet(comet).balanceOf(msg.sender);

        IERC20(asset).safeTransferFrom(msg.sender, address(this), amount);
        IERC20(asset).forceApprove(comet, amount);
        IComet(comet).supplyTo(msg.sender, asset, amount);

        uint256 afterBal = IComet(comet).balanceOf(msg.sender);
        cometCredited = afterBal - before_;

        emit BaseProxyEvents.Deposit(msg.sender, comet, asset, amount, cometCredited);
    }

    function withdraw(address asset, address comet, uint256 amount)
        external
        whenNotPaused
        nonReentrant
        returns (uint256 underlyingWithdrawn)
    {
        if (amount == 0) revert BaseProxyErrors.BaseProxy_ZeroAmount();
        _requireWhitelisted(asset, comet);
        if (!IComet(comet).isAllowed(msg.sender, address(this))) {
            revert BaseProxyErrors.BaseProxy_AssetMismatch(); // reused: caller has not granted Comet manager rights
        }

        uint256 assetBefore = IERC20(asset).balanceOf(msg.sender);
        IComet(comet).withdrawFrom(msg.sender, msg.sender, asset, amount);
        uint256 assetAfter = IERC20(asset).balanceOf(msg.sender);

        underlyingWithdrawn = assetAfter - assetBefore;
        emit BaseProxyEvents.Withdraw(msg.sender, comet, asset, underlyingWithdrawn, amount);
    }
}
