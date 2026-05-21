// SPDX-License-Identifier: MIT
pragma solidity 0.8.25;

import {SafeERC20} from "@openzeppelin/contracts/token/ERC20/utils/SafeERC20.sol";
import {IERC20} from "@openzeppelin/contracts/token/ERC20/IERC20.sol";

import {BaseProxy} from "./BaseProxy.sol";
import {BaseProxyErrors} from "./BaseProxyErrors.sol";
import {BaseProxyEvents} from "./BaseProxyEvents.sol";
import {IAaveV3Pool} from "../interfaces/IAaveV3Pool.sol";

/// @title AaveV3Proxy
/// @notice Singleton proxy for Aave V3 (and ABI-identical forks like Sparklend).
///         Whitelisted `(asset, pool)` pairs are deposit/withdraw routes; the
///         Pool address is supplied per-call because Sparklend uses the same
///         ABI as Aave V3 but a different Pool deployment.
///
///         Deposit flow:
///           Safe.approve(this, amount); Safe→Proxy.deposit(asset, pool, amount).
///           Proxy pulls asset from Safe, supplies to Pool with onBehalfOf=Safe.
///           aTokens mint to Safe directly.
///
///         Withdraw flow:
///           Safe.approve(aToken, this, amount); Safe→Proxy.withdraw(asset, pool, amount).
///           Proxy pulls aTokens from Safe, calls Pool.withdraw(asset, amount, Safe).
///           Aave burns Proxy-held aTokens, sends underlying to Safe.
contract AaveV3Proxy is BaseProxy {
    using SafeERC20 for IERC20;

    constructor(address admin_, address initialFeeRecipient_, string memory version_)
        BaseProxy(admin_, initialFeeRecipient_, version_)
    {}

    /// @notice Sanity-check that `target` (an Aave V3 Pool) supports `asset` —
    ///         i.e. `Pool.getReserveData(asset).aTokenAddress != 0`.
    function _verifyAssetTargetBinding(address asset, address target) internal view override {
        (,,,,,,,, address aToken,,,,,,) = IAaveV3Pool(target).getReserveData(asset);
        if (aToken == address(0)) revert BaseProxyErrors.BaseProxy_AssetMismatch();
    }

    /// @notice Get the aToken for an asset on a pool.
    function getAToken(address asset, address pool) public view returns (address aToken) {
        (,,,,,,,, aToken,,,,,,) = IAaveV3Pool(pool).getReserveData(asset);
    }

    // ----------------------------------------------------------
    // Deposit
    // ----------------------------------------------------------

    /// @notice Supply `amount` of `asset` to the bound Aave V3 `pool` on behalf
    ///         of `msg.sender`. The caller (a user Safe) must have approved
    ///         this proxy for the asset.
    function deposit(address asset, address pool, uint256 amount)
        external
        whenNotPaused
        nonReentrant
        returns (uint256 aTokensMinted)
    {
        if (amount == 0) revert BaseProxyErrors.BaseProxy_ZeroAmount();
        _requireWhitelisted(asset, pool);
        _enforceSameBlockGuard(asset, msg.sender);

        address aToken = getAToken(asset, pool);
        uint256 aBefore = IERC20(aToken).balanceOf(msg.sender);

        IERC20(asset).safeTransferFrom(msg.sender, address(this), amount);
        IERC20(asset).forceApprove(pool, amount);
        IAaveV3Pool(pool).supply(asset, amount, msg.sender, 0);

        uint256 aAfter = IERC20(aToken).balanceOf(msg.sender);
        aTokensMinted = aAfter - aBefore;

        emit BaseProxyEvents.Deposit(msg.sender, pool, asset, amount, aTokensMinted);
    }

    // ----------------------------------------------------------
    // Withdraw
    // ----------------------------------------------------------

    /// @notice Withdraw `amount` of `asset` from the bound Aave V3 `pool`,
    ///         routing the underlying back to `msg.sender`. `amount` is in
    ///         UNDERLYING; pass `type(uint256).max` for full balance.
    function withdraw(address asset, address pool, uint256 amount)
        external
        whenNotPaused
        nonReentrant
        returns (uint256 underlyingWithdrawn)
    {
        if (amount == 0) revert BaseProxyErrors.BaseProxy_ZeroAmount();
        _requireWhitelisted(asset, pool);

        address aToken = getAToken(asset, pool);

        // Resolve "max" to the actual aToken balance of the caller so we know
        // how many aTokens to pull.
        uint256 aTokensToPull;
        if (amount == type(uint256).max) {
            aTokensToPull = IERC20(aToken).balanceOf(msg.sender);
            if (aTokensToPull == 0) revert BaseProxyErrors.BaseProxy_ZeroShares();
        } else {
            aTokensToPull = amount;
        }

        // Pull aTokens from caller. Aave aTokens are scaled, but the V3
        // aToken's transferFrom moves the underlying-equivalent quantity.
        IERC20(aToken).safeTransferFrom(msg.sender, address(this), aTokensToPull);

        // Now this contract holds aTokens; Pool.withdraw burns from msg.sender
        // (the proxy) and sends underlying to `to` (the caller's Safe).
        uint256 assetBefore = IERC20(asset).balanceOf(msg.sender);
        // Aave returns the actual withdrawn underlying amount.
        // `amount = max` is allowed and Aave interprets it as full Proxy-held balance.
        IAaveV3Pool(pool).withdraw(asset, amount == type(uint256).max ? type(uint256).max : aTokensToPull, msg.sender);
        uint256 assetAfter = IERC20(asset).balanceOf(msg.sender);

        underlyingWithdrawn = assetAfter - assetBefore;

        // Sweep any residual aToken dust back to the Safe — defensive against
        // rounding leaving a small balance on the proxy.
        uint256 residualA = IERC20(aToken).balanceOf(address(this));
        if (residualA > 0) IERC20(aToken).safeTransfer(msg.sender, residualA);

        emit BaseProxyEvents.Withdraw(msg.sender, pool, asset, underlyingWithdrawn, aTokensToPull);
    }
}
