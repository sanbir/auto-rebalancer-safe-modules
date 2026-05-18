// SPDX-License-Identifier: MIT
pragma solidity 0.8.25;

import {AaveV3WithdrawalModule} from "../aave-v3/AaveV3WithdrawalModule.sol";

/// @title SparklendWithdrawalModule
/// @notice Sparklend forks Aave V3 verbatim. See SparklendDepositModule for address.
contract SparklendWithdrawalModule is AaveV3WithdrawalModule {
    constructor(address safe_, address sparklendPool_, address asset_, address rebalancerBot_)
        AaveV3WithdrawalModule(safe_, sparklendPool_, asset_, rebalancerBot_)
    {}
}
