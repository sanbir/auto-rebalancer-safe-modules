// SPDX-License-Identifier: MIT
pragma solidity 0.8.25;

import {AaveV3DepositModule} from "../aave-v3/AaveV3DepositModule.sol";

/// @title SparklendDepositModule
/// @notice Sparklend forks Aave V3 verbatim — the `Pool.supply` signature is identical.
///         Verified against the live Sparklend Pool at 0xC13e21B648A5Ee794902342038FF3aDAB66BE987.
///         Covers `sparklend:USDS`, `sparklend:USDT`, and `spark-savings:USDT` (which is
///         the Sparklend USDT AToken).
contract SparklendDepositModule is AaveV3DepositModule {
    constructor(address safe_, address sparklendPool_, address asset_, address rebalancerBot_)
        AaveV3DepositModule(safe_, sparklendPool_, asset_, rebalancerBot_)
    {}
}
