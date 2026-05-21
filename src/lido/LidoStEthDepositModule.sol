// SPDX-License-Identifier: MIT
pragma solidity 0.8.25;

import {BaseRebalancerModule} from "../base/BaseRebalancerModule.sol";
import {IStETH} from "../interfaces/ILido.sol";

/// @title LidoStEthDepositModule
/// @notice Direct-from-Safe: stETH.submit{value: amount}(0). Proxying adds
///         nothing (`submit` mints to msg.sender; routing via a proxy would
///         require an extra transfer step to send stETH back to the Safe).
///
///         Bound to (Safe, stETH, rebalancerBot). The "proxy" immutable is
///         set to stETH for interface symmetry; there is no Auto-Rebalancer
///         proxy contract on the Lido deposit path.
contract LidoStEthDepositModule is BaseRebalancerModule {
    error LidoStakeLimitExceeded();

    constructor(address safe_, address stEth_, address rebalancerBot_)
        BaseRebalancerModule(safe_, stEth_, stEth_, stEth_, rebalancerBot_)
    {}

    event StEthStakeExecuted(address indexed caller, uint256 ethStaked, uint256 stEthMinted);

    function deposit(uint256 amount) external nonReentrant returns (uint256 stEthMinted) {
        _checkAuthorized();
        if (amount == 0) revert ZeroAmount();
        if (safe.balance < amount) revert InsufficientBalance();
        if (IStETH(target).getCurrentStakeLimit() < amount) revert LidoStakeLimitExceeded();

        uint256 stEthBefore = IStETH(target).balanceOf(safe);
        _drive(target, amount, abi.encodeCall(IStETH.submit, (address(0))));
        uint256 stEthAfter = IStETH(target).balanceOf(safe);

        stEthMinted = stEthAfter - stEthBefore;
        emit StEthStakeExecuted(msg.sender, amount, stEthMinted);
    }
}
