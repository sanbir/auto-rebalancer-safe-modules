// SPDX-License-Identifier: MIT
pragma solidity 0.8.25;

import {SafeERC20} from "@openzeppelin/contracts/token/ERC20/utils/SafeERC20.sol";
import {IERC20} from "@openzeppelin/contracts/token/ERC20/IERC20.sol";

import {BaseProxy} from "./BaseProxy.sol";
import {BaseProxyErrors} from "./BaseProxyErrors.sol";
import {BaseProxyEvents} from "./BaseProxyEvents.sol";
import {ILidoWithdrawalQueue} from "../interfaces/ILido.sol";

/// @title LidoStEthWithdrawalProxy
/// @notice Singleton proxy for Lido v2 stETH → ETH withdrawal queue.
///         Whitelist is on `(stETH asset, WithdrawalQueue target)` — a single
///         entry per chain (mainnet: stETH `0xae7a…fE84`, queue `0x889e…F9B1`).
///
///         Flow:
///           Safe.approve(stETH, this, amount); Safe→Proxy.requestWithdrawal(...).
///           Proxy pulls stETH from Safe, calls `requestWithdrawals(amounts, Safe)`.
///           NFT mints to Safe, claimable after Lido's oracle finalisation.
contract LidoStEthWithdrawalProxy is BaseProxy {
    using SafeERC20 for IERC20;

    constructor(address admin_, address initialFeeRecipient_, string memory version_)
        BaseProxy(admin_, initialFeeRecipient_, version_)
    {}

    function _verifyAssetTargetBinding(address asset, address target) internal view override {
        // Soft check: the queue exposes MIN/MAX withdrawal amount constants —
        // calling either as a view sanity-checks the target. Asset binding to
        // stETH is operator-set.
        ILidoWithdrawalQueue(target).MIN_STETH_WITHDRAWAL_AMOUNT();
        if (asset == address(0) || target == address(0)) revert BaseProxyErrors.BaseProxy_AssetMismatch();
    }

    function requestWithdrawal(address stEth, address queue, uint256 stEthAmount)
        external
        whenNotPaused
        nonReentrant
        returns (uint256[] memory requestIds)
    {
        if (stEthAmount == 0) revert BaseProxyErrors.BaseProxy_ZeroAmount();
        _requireWhitelisted(stEth, queue);

        uint256 minA = ILidoWithdrawalQueue(queue).MIN_STETH_WITHDRAWAL_AMOUNT();
        uint256 maxA = ILidoWithdrawalQueue(queue).MAX_STETH_WITHDRAWAL_AMOUNT();
        if (stEthAmount < minA || stEthAmount > maxA) revert BaseProxyErrors.BaseProxy_InsufficientOutput();

        // Pull stETH from caller (the Safe) into the proxy.
        IERC20(stEth).safeTransferFrom(msg.sender, address(this), stEthAmount);
        IERC20(stEth).forceApprove(queue, stEthAmount);

        uint256[] memory amounts = new uint256[](1);
        amounts[0] = stEthAmount;

        uint256 nftBefore = ILidoWithdrawalQueue(queue).balanceOf(msg.sender);
        requestIds = ILidoWithdrawalQueue(queue).requestWithdrawals(amounts, msg.sender);
        uint256 nftAfter = ILidoWithdrawalQueue(queue).balanceOf(msg.sender);

        emit BaseProxyEvents.WithdrawalRequest(msg.sender, queue, stEthAmount, requestIds[0], nftAfter - nftBefore);
    }
}
