// SPDX-License-Identifier: MIT
pragma solidity 0.8.25;

import {BaseRebalancerModule} from "../base/BaseRebalancerModule.sol";
import {IERC20Min} from "../interfaces/IERC20Min.sol";
import {ILidoWithdrawalQueue} from "../interfaces/ILido.sol";

/// @title LidoStEthWithdrawalRequestModule
/// @notice Initiates a Lido stETH → ETH withdrawal by enqueueing a request in
///         WithdrawalQueueERC721 (0x889edC2eDab5f40e902b864aD4d7AdE8E412F9B1).
///         A withdrawal NFT is minted to the Safe; ETH is delivered after Lido's
///         oracle finalises the request (~1–7 days), at which point `LidoStEthClaimModule`
///         or any Safe-signed direct call can complete the withdrawal.
///
///         Pinning:
///           - `owner` parameter of `requestWithdrawals` is pinned to the Safe in calldata.
///           - The NFT receiver is the Safe by Lido's contract logic (NFT mints to `_owner`).
contract LidoStEthWithdrawalRequestModule is BaseRebalancerModule {
    /// @notice The stETH ERC-20 contract (asset spent to enqueue the withdrawal).
    address public immutable stEth;

    event LidoWithdrawalRequested(
        address indexed caller, uint256 stEthAmount, uint256 firstRequestId, uint256 nftCount
    );

    error AmountBelowLidoMinimum();
    error AmountAboveLidoMaximum();

    constructor(address safe_, address withdrawalQueue_, address stEth_, address rebalancerBot_)
        BaseRebalancerModule(safe_, withdrawalQueue_, stEth_, rebalancerBot_)
    {
        if (stEth_ == address(0)) revert ZeroAddress();
        stEth = stEth_;
    }

    /// @notice Enqueue a withdrawal request of `stEthAmount` stETH owned by the Safe.
    /// @dev    Lido enforces MIN_STETH_WITHDRAWAL_AMOUNT and MAX_STETH_WITHDRAWAL_AMOUNT
    ///         per single request. We do not chunk; callers requesting larger amounts
    ///         can split into multiple module calls.
    /// @return requestIds Single-element array with the minted NFT id.
    function requestWithdrawal(uint256 stEthAmount) external returns (uint256[] memory requestIds) {
        _checkAuthorized();
        if (stEthAmount == 0) revert ZeroAmount();
        if (IERC20Min(stEth).balanceOf(safe) < stEthAmount) revert InsufficientBalance();
        if (stEthAmount < ILidoWithdrawalQueue(target).MIN_STETH_WITHDRAWAL_AMOUNT()) revert AmountBelowLidoMinimum();
        if (stEthAmount > ILidoWithdrawalQueue(target).MAX_STETH_WITHDRAWAL_AMOUNT()) revert AmountAboveLidoMaximum();

        // USDT-safe pattern (works for stETH which has standard ERC-20 approve).
        _drive(stEth, abi.encodeCall(IERC20Min.approve, (target, 0)));
        _drive(stEth, abi.encodeCall(IERC20Min.approve, (target, stEthAmount)));

        uint256[] memory amounts = new uint256[](1);
        amounts[0] = stEthAmount;

        uint256 nftCountBefore = ILidoWithdrawalQueue(target).balanceOf(safe);
        _drive(target, abi.encodeCall(ILidoWithdrawalQueue.requestWithdrawals, (amounts, safe)));
        uint256 nftCountAfter = ILidoWithdrawalQueue(target).balanceOf(safe);

        if (nftCountAfter == nftCountBefore) revert SafeCallFailed();

        // Reset any residual allowance defensively.
        _drive(stEth, abi.encodeCall(IERC20Min.approve, (target, 0)));

        requestIds = new uint256[](1);
        requestIds[0] = ILidoWithdrawalQueue(target).getLastRequestId();

        emit LidoWithdrawalRequested(msg.sender, stEthAmount, requestIds[0], nftCountAfter - nftCountBefore);
    }

    function innerSelector() external pure returns (bytes4) {
        return ILidoWithdrawalQueue.requestWithdrawals.selector;
    }
}
