// SPDX-License-Identifier: MIT
pragma solidity 0.8.25;

import {Erc4626DepositModule} from "../base/Erc4626DepositModule.sol";

/// @title SparkSavingsDepositModule
/// @notice Deposits USDC into Spark Savings sUSDC. Verified against sUSDC at
///         0xBc65ad17c5C0a2A4D159fa5a503f4992c7B545FE (asset = USDC). For USDT, use
///         SparklendDepositModule with asset = USDT instead (spUSDT is an Aave AToken).
contract SparkSavingsDepositModule is Erc4626DepositModule {
    constructor(address safe_, address sUsdc_, address usdc_, address rebalancerBot_)
        Erc4626DepositModule(safe_, sUsdc_, usdc_, rebalancerBot_)
    {}
}
