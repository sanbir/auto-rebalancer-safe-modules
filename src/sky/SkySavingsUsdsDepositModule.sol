// SPDX-License-Identifier: MIT
pragma solidity 0.8.25;

import {Erc4626DepositModule} from "../base/Erc4626DepositModule.sol";

/// @title SkySavingsUsdsDepositModule
/// @notice Deposits USDS into Sky Savings (sUSDS), the rebadged Maker Savings module.
///         Verified against sUSDS at 0xa3931d71877C0E7a3148CB7Eb4463524FEc27fbD (asset = USDS).
contract SkySavingsUsdsDepositModule is Erc4626DepositModule {
    constructor(address safe_, address sUsds_, address usds_, address rebalancerBot_)
        Erc4626DepositModule(safe_, sUsds_, usds_, rebalancerBot_)
    {}
}
