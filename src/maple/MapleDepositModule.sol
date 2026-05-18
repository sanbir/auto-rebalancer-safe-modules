// SPDX-License-Identifier: MIT
pragma solidity 0.8.25;

import {Erc4626DepositModule} from "../base/Erc4626DepositModule.sol";

/// @title MapleDepositModule
/// @notice Deposit into a Maple Pool. Maple Pools implement the ERC-4626 deposit
///         interface verbatim — the only Maple-specific concern is that the Safe
///         address must hold Maple's deposit permission bitmap (managed off-chain by
///         the Maple PermissionsAdmin). This module is a thin Erc4626DepositModule.
///
///         Reference deployments (Ethereum mainnet):
///           - syrupUSDC pool = 0x80ac24aA929eaF5013f6436cdA2a7ba190f5Cc0b (USDC)
///           - syrupUSDT pool = 0x356B8d89c1e1239Cbbb9dE4815c39A1474d5BA7D (USDT)
contract MapleDepositModule is Erc4626DepositModule {
    constructor(address safe_, address maplePool_, address asset_, address rebalancerBot_)
        Erc4626DepositModule(safe_, maplePool_, asset_, rebalancerBot_)
    {}
}
