// SPDX-License-Identifier: MIT
pragma solidity 0.8.25;

import {Erc4626WithdrawalModule} from "../base/Erc4626WithdrawalModule.sol";

/// @title FluidLendWithdrawalModule
/// @notice Redeems Fluid fTokens (fUSDC, fUSDT). See FluidLendDepositModule for addresses.
contract FluidLendWithdrawalModule is Erc4626WithdrawalModule {
    constructor(address safe_, address fToken_, address asset_, address rebalancerBot_)
        Erc4626WithdrawalModule(safe_, fToken_, asset_, rebalancerBot_)
    {}
}
