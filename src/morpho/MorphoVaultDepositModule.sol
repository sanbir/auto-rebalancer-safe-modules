// SPDX-License-Identifier: MIT
pragma solidity 0.8.25;

import {Erc4626DepositModule} from "../base/Erc4626DepositModule.sol";

/// @title MorphoVaultDepositModule
/// @notice Deposit into any MetaMorpho ERC-4626 vault. Verified against
///         `morpho/metamorpho/src/MetaMorpho.sol`.
///
///         Reference deployments (Ethereum mainnet):
///           - Steakhouse USDC    = 0xBeEf01735C132Ada46AA9aA4c54623cAA92A64CB (USDC)
///           - Steakhouse USDT    = 0xbEef047a543E45807105E51A8BBEFCc5950fcfBa (USDT)
///           - Gauntlet USDC Prime = 0xdd0F28e19C1780eB6396170735D45153D261490d (USDC)
///           - Gauntlet USDC Core  = 0x8eB67A509616cd6A7c1B3c8C21D48FF57df3d458 (USDC)
contract MorphoVaultDepositModule is Erc4626DepositModule {
    constructor(address safe_, address metaMorpho_, address asset_, address rebalancerBot_)
        Erc4626DepositModule(safe_, metaMorpho_, asset_, rebalancerBot_)
    {}
}
