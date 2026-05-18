// SPDX-License-Identifier: MIT
pragma solidity 0.8.25;

import {Erc4626WithdrawalModule} from "../base/Erc4626WithdrawalModule.sol";

/// @title SkySavingsUsdsWithdrawalModule
/// @notice Redeems sUSDS for USDS. See SkySavingsUsdsDepositModule for addresses.
contract SkySavingsUsdsWithdrawalModule is Erc4626WithdrawalModule {
    constructor(address safe_, address sUsds_, address usds_, address rebalancerBot_)
        Erc4626WithdrawalModule(safe_, sUsds_, usds_, rebalancerBot_)
    {}
}
