// SPDX-License-Identifier: MIT
pragma solidity 0.8.25;

import {BaseRebalancerModule} from "../base/BaseRebalancerModule.sol";
import {LidoStEthWithdrawalProxy} from "../proxies/LidoStEthWithdrawalProxy.sol";

interface IERC20Min {
    function approve(address, uint256) external returns (bool);
}

/// @title LidoStEthWithdrawalRequestModule
/// @notice Approves stETH to `LidoStEthWithdrawalProxy` and forwards a
///         single-amount withdrawal request. The NFT mints to the Safe.
contract LidoStEthWithdrawalRequestModule is BaseRebalancerModule {
    /// @dev `target` is the WithdrawalQueue address; `asset` is stETH.
    constructor(address safe_, address proxy_, address queue_, address stEth_, address rebalancerBot_)
        BaseRebalancerModule(safe_, proxy_, queue_, stEth_, rebalancerBot_)
    {
        if (stEth_ == address(0)) revert ZeroAddress();
    }

    event WithdrawalRequestForwarded(address indexed caller, uint256 stEthAmount, uint256 firstRequestId);

    function requestWithdrawal(uint256 stEthAmount)
        external
        nonReentrant
        returns (uint256[] memory requestIds)
    {
        _checkAuthorized();
        if (stEthAmount == 0) revert ZeroAmount();
        if (_balanceOf(asset, safe) < stEthAmount) revert InsufficientBalance();

        _drive(asset, abi.encodeCall(IERC20Min.approve, (proxy, 0)));
        _drive(asset, abi.encodeCall(IERC20Min.approve, (proxy, stEthAmount)));
        _drive(proxy, abi.encodeCall(LidoStEthWithdrawalProxy.requestWithdrawal, (asset, target, stEthAmount)));
        _drive(asset, abi.encodeCall(IERC20Min.approve, (proxy, 0)));

        // We don't have the return value; just emit the requested amount.
        requestIds = new uint256[](1);
        requestIds[0] = 0;
        emit WithdrawalRequestForwarded(msg.sender, stEthAmount, 0);
    }
}
