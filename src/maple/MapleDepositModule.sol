// SPDX-License-Identifier: MIT
pragma solidity 0.8.25;

import {Erc4626DepositModule} from "../base/Erc4626DepositModule.sol";

/// @notice Maple pools implement ERC-4626 deposit verbatim. The proxy's
///         whitelist plus Maple's off-chain lender-bitmap permission both
///         apply.
contract MapleDepositModule is Erc4626DepositModule {
    constructor(address safe_, address proxy_, address pool_, address asset_, address rebalancerBot_)
        Erc4626DepositModule(safe_, proxy_, pool_, asset_, rebalancerBot_)
    {}
}
