// SPDX-License-Identifier: MIT
pragma solidity 0.8.25;

import {AaveV3WithdrawalModule} from "../aave-v3/AaveV3WithdrawalModule.sol";

/// @notice Sparklend forks Aave V3 — same Proxy code, different Pool address.
contract SparklendWithdrawalModule is AaveV3WithdrawalModule {
    constructor(address safe_, address proxy_, address sparkPool_, address asset_, address rebalancerBot_)
        AaveV3WithdrawalModule(safe_, proxy_, sparkPool_, asset_, rebalancerBot_)
    {}
}
