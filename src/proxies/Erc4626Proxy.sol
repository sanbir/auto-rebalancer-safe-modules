// SPDX-License-Identifier: MIT
pragma solidity 0.8.25;

import {SafeERC20} from "@openzeppelin/contracts/token/ERC20/utils/SafeERC20.sol";
import {IERC20} from "@openzeppelin/contracts/token/ERC20/IERC20.sol";
import {Math} from "@openzeppelin/contracts/utils/math/Math.sol";

import {BaseProxy} from "./BaseProxy.sol";
import {BaseProxyErrors} from "./BaseProxyErrors.sol";
import {BaseProxyEvents} from "./BaseProxyEvents.sol";
import {IERC4626Min} from "../interfaces/IERC4626Min.sol";

/// @title Erc4626Proxy
/// @notice Singleton proxy for any ERC-4626 vault — covers MetaMorpho
///         (Steakhouse, Gauntlet), Sky Savings (sUSDS), Sky DSR (sDAI),
///         Spark Savings (sUSDC), Fluid (fUSDC, fUSDT), Maple deposit-side,
///         Ethena (sUSDe) deposit-side.
///
///         Includes `reallocate(fromVault, toVault, …)` (the only operation
///         that charges the routing fee) — mirroring Rosetta's
///         `MorphoProxy.reallocate` economic model exactly.
contract Erc4626Proxy is BaseProxy {
    using SafeERC20 for IERC20;
    using Math for uint256;

    constructor(address admin_, address initialFeeRecipient_, string memory version_)
        BaseProxy(admin_, initialFeeRecipient_, version_)
    {}

    function _verifyAssetTargetBinding(address asset, address target) internal view override {
        if (IERC4626Min(target).asset() != asset) revert BaseProxyErrors.BaseProxy_AssetMismatch();
    }

    // ----------------------------------------------------------
    // Deposit
    // ----------------------------------------------------------

    function deposit(address asset, address vault, uint256 amount)
        external
        whenNotPaused
        nonReentrant
        returns (uint256 sharesMinted)
    {
        if (amount == 0) revert BaseProxyErrors.BaseProxy_ZeroAmount();
        _requireWhitelisted(asset, vault);
        _enforceSameBlockGuard(asset, msg.sender);

        IERC20(asset).safeTransferFrom(msg.sender, address(this), amount);
        IERC20(asset).forceApprove(vault, amount);
        sharesMinted = IERC4626Min(vault).deposit(amount, msg.sender);

        emit BaseProxyEvents.Deposit(msg.sender, vault, asset, amount, sharesMinted);
    }

    // ----------------------------------------------------------
    // Redeem
    // ----------------------------------------------------------

    /// @notice Redeem `shares` of the bound `vault` for `asset`, sending
    ///         underlying to `msg.sender` (the caller's Safe). The caller
    ///         MUST have approved this proxy on the vault's share-ERC-20
    ///         for at least `shares`.
    function redeem(address asset, address vault, uint256 shares)
        external
        whenNotPaused
        nonReentrant
        returns (uint256 assetsReturned)
    {
        if (shares == 0) revert BaseProxyErrors.BaseProxy_ZeroShares();
        _requireWhitelisted(asset, vault);

        uint256 assetBefore = IERC20(asset).balanceOf(msg.sender);
        assetsReturned = IERC4626Min(vault).redeem(shares, msg.sender, msg.sender);
        uint256 assetAfter = IERC20(asset).balanceOf(msg.sender);
        // Defensive: trust the balance delta over the return value.
        uint256 delta = assetAfter - assetBefore;
        if (delta < assetsReturned) assetsReturned = delta;

        emit BaseProxyEvents.Withdraw(msg.sender, vault, asset, assetsReturned, shares);
    }

    // ----------------------------------------------------------
    // Reallocate (charges routing fee)
    // ----------------------------------------------------------

    /// @notice Atomically move a position from one whitelisted vault to
    ///         another, optionally topping up with `newAssetsToDeposit`.
    ///         Charges `fee` × redeemed-underlying as the routing fee,
    ///         payable in `asset` to `feeRecipient`.
    function reallocate(
        address asset,
        address fromVault,
        address toVault,
        uint256 sharesIn,
        uint256 newAssetsToDeposit
    ) external whenNotPaused nonReentrant returns (uint256 newShares) {
        if (sharesIn == 0) revert BaseProxyErrors.BaseProxy_ZeroShares();
        if (fromVault == toVault) revert BaseProxyErrors.BaseProxy_SameTargetReallocation();
        _requireWhitelisted(asset, fromVault);
        _requireWhitelisted(asset, toVault);
        _enforceSameBlockGuard(asset, msg.sender);

        // Redeem from old vault into this proxy (we re-deposit ourselves).
        uint256 assets = IERC4626Min(fromVault).redeem(sharesIn, address(this), msg.sender);

        // Pay the routing fee in `asset` to the fee recipient.
        uint256 _fee = _calculateFee(assets);
        uint256 netAssets = assets - _fee;
        if (_fee > 0) IERC20(asset).safeTransfer(feeRecipient, _fee);

        // Optionally top up with fresh asset from the caller.
        if (newAssetsToDeposit > 0) {
            IERC20(asset).safeTransferFrom(msg.sender, address(this), newAssetsToDeposit);
            netAssets += newAssetsToDeposit;
        }

        IERC20(asset).forceApprove(toVault, netAssets);
        newShares = IERC4626Min(toVault).deposit(netAssets, msg.sender);

        emit BaseProxyEvents.Reallocate(
            msg.sender, fromVault, toVault, asset, sharesIn, netAssets, newAssetsToDeposit, newShares, _fee
        );
    }
}
