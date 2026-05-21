// SPDX-License-Identifier: MIT
pragma solidity 0.8.25;

import {Erc4626WithdrawalModule} from "../base/Erc4626WithdrawalModule.sol";

contract SkySavingsUsdsWithdrawalModule is Erc4626WithdrawalModule {
    constructor(address safe_, address proxy_, address sUsds_, address usds_, address rebalancerBot_)
        Erc4626WithdrawalModule(safe_, proxy_, sUsds_, usds_, rebalancerBot_)
    {}
}
