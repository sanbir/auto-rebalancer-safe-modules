// SPDX-License-Identifier: MIT
pragma solidity 0.8.25;

import {AaveV3DepositModule} from "../aave-v3/AaveV3DepositModule.sol";

/// @notice Sparklend forks Aave V3 — same Proxy code, different Pool address.
contract SparklendDepositModule is AaveV3DepositModule {
    constructor(address safe_, address proxy_, address sparkPool_, address asset_, address rebalancerBot_)
        AaveV3DepositModule(safe_, proxy_, sparkPool_, asset_, rebalancerBot_)
    {}
}
