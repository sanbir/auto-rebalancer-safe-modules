// SPDX-License-Identifier: MIT
pragma solidity 0.8.25;

import {BaseRebalancerModule} from "../base/BaseRebalancerModule.sol";
import {IStETH} from "../interfaces/ILido.sol";

/// @title LidoStEthDepositModule
/// @notice Stake ETH from the Safe directly into Lido's stETH contract via `submit`.
///         stETH is minted 1:1 against ETH to the Safe.
///
///         Verified against stETH at 0xae7ab96520DE3A18E5e111B5EaAb095312D7fE84.
///
///         Caveats:
///           - `target` is the stETH contract, `asset` is also stETH (the receipt token
///             whose balance delta serves as ground truth).
///           - Source is native ETH held by the Safe — NO ERC-20 approve dance.
///           - Lido enforces a `getCurrentStakeLimit()` quota; the module reverts via
///             the underlying contract if the limit is exceeded.
contract LidoStEthDepositModule is BaseRebalancerModule {
    /// @notice Emitted on every successful stake.
    /// @param caller          rebalancerBot or Safe owner
    /// @param ethStaked       ETH consumed from the Safe
    /// @param stEthMinted     stETH balance delta on the Safe (rebasing token; this is
    ///                        the underlying-denominated mint amount at current rate)
    event StEthStakeExecuted(address indexed caller, uint256 ethStaked, uint256 stEthMinted);

    error LidoStakeLimitExceeded();

    constructor(address safe_, address stEth_, address rebalancerBot_)
        BaseRebalancerModule(safe_, stEth_, stEth_, rebalancerBot_)
    {}

    /// @notice Stake `amount` wei of ETH from the Safe into Lido stETH.
    /// @return stEthMinted Increase in the Safe's stETH balance.
    function deposit(uint256 amount) external returns (uint256 stEthMinted) {
        _checkAuthorized();
        if (amount == 0) revert ZeroAmount();
        if (safe.balance < amount) revert InsufficientBalance();
        if (IStETH(target).getCurrentStakeLimit() < amount) revert LidoStakeLimitExceeded();

        uint256 stEthBefore = IStETH(target).balanceOf(safe);

        // Safe-driven: stETH.submit{value: amount}(referral=address(0)).
        _drive(target, amount, abi.encodeCall(IStETH.submit, (address(0))));

        uint256 stEthAfter = IStETH(target).balanceOf(safe);
        if (stEthAfter <= stEthBefore) revert SafeCallFailed();
        stEthMinted = stEthAfter - stEthBefore;

        emit StEthStakeExecuted(msg.sender, amount, stEthMinted);
    }

    function innerSelector() external pure returns (bytes4) {
        return IStETH.submit.selector;
    }
}
