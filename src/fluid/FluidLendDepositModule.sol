// SPDX-License-Identifier: MIT
pragma solidity 0.8.25;

import {Erc4626DepositModule} from "../base/Erc4626DepositModule.sol";

/// @title FluidLendDepositModule
/// @notice Deposits into Fluid fTokens (ERC-4626 lending vaults from Instadapp).
///         Mainnet:
///           - fUSDC = 0x9Fb7b4477576Fe5B32be4C1843aFB1e55F251B33 (asset = USDC)
///           - fUSDT = 0x5C20B550819128074FD538Edf79791733ccEdd18 (asset = USDT)
contract FluidLendDepositModule is Erc4626DepositModule {
    constructor(address safe_, address fToken_, address asset_, address rebalancerBot_)
        Erc4626DepositModule(safe_, fToken_, asset_, rebalancerBot_)
    {}
}
