// SPDX-License-Identifier: MIT
pragma solidity 0.8.25;

import {Erc4626DepositModule} from "../base/Erc4626DepositModule.sol";

contract MorphoVaultDepositModule is Erc4626DepositModule {
    constructor(address safe_, address proxy_, address metaMorpho_, address asset_, address rebalancerBot_)
        Erc4626DepositModule(safe_, proxy_, metaMorpho_, asset_, rebalancerBot_)
    {}
}
