// SPDX-License-Identifier: MIT
pragma solidity 0.8.25;

import {Erc4626DepositModule} from "../base/Erc4626DepositModule.sol";

contract SkySavingsUsdsDepositModule is Erc4626DepositModule {
    constructor(address safe_, address proxy_, address sUsds_, address usds_, address rebalancerBot_)
        Erc4626DepositModule(safe_, proxy_, sUsds_, usds_, rebalancerBot_)
    {}
}
