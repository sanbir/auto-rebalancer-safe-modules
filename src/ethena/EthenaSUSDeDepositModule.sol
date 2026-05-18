// SPDX-License-Identifier: MIT
pragma solidity 0.8.25;

import {Erc4626DepositModule} from "../base/Erc4626DepositModule.sol";

/// @title EthenaSUSDeDepositModule
/// @notice Deposit USDe into Ethena sUSDe (or ENA into sENA) — straight ERC-4626 deposit.
///         Mainnet:
///           - USDe  = 0x4c9EDD5852cd905f086C759E8383e09bff1E68B3
///           - sUSDe = 0x9D39A5DE30e57443BfF2A8307A4256c8797A3497
contract EthenaSUSDeDepositModule is Erc4626DepositModule {
    constructor(address safe_, address sUsde_, address usde_, address rebalancerBot_)
        Erc4626DepositModule(safe_, sUsde_, usde_, rebalancerBot_)
    {}
}
