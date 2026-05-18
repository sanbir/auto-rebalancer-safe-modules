// SPDX-License-Identifier: MIT
pragma solidity 0.8.25;

import {Erc4626WithdrawalModule} from "../base/Erc4626WithdrawalModule.sol";

/// @title SkyDsrWithdrawalModule
/// @notice Redeems sDAI for DAI. See SkyDsrDepositModule for addresses.
contract SkyDsrWithdrawalModule is Erc4626WithdrawalModule {
    constructor(address safe_, address sDai_, address dai_, address rebalancerBot_)
        Erc4626WithdrawalModule(safe_, sDai_, dai_, rebalancerBot_)
    {}
}
