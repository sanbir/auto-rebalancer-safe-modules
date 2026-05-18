// SPDX-License-Identifier: MIT
pragma solidity 0.8.25;

import {Erc4626DepositModule} from "../base/Erc4626DepositModule.sol";

/// @title SkyDsrDepositModule
/// @notice Deposits DAI into sDAI (the DSR). Verified against sDAI at
///         0x83F20F44975D03b1b09e64809B757c47f942BEeA (asset = DAI).
contract SkyDsrDepositModule is Erc4626DepositModule {
    constructor(address safe_, address sDai_, address dai_, address rebalancerBot_)
        Erc4626DepositModule(safe_, sDai_, dai_, rebalancerBot_)
    {}
}
