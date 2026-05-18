// SPDX-License-Identifier: MIT
pragma solidity 0.8.25;

import {Erc4626WithdrawalModule} from "../base/Erc4626WithdrawalModule.sol";

/// @title SparkSavingsWithdrawalModule
/// @notice Redeems Spark Savings sUSDC for USDC. See SparkSavingsDepositModule for addresses.
contract SparkSavingsWithdrawalModule is Erc4626WithdrawalModule {
    constructor(address safe_, address sUsdc_, address usdc_, address rebalancerBot_)
        Erc4626WithdrawalModule(safe_, sUsdc_, usdc_, rebalancerBot_)
    {}
}
