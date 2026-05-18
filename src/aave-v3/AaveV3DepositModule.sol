// SPDX-License-Identifier: MIT
pragma solidity 0.8.25;

import {BaseDepositModule} from "../base/BaseDepositModule.sol";
import {IAaveV3Pool} from "../interfaces/IAaveV3Pool.sol";

/// @title AaveV3DepositModule
/// @notice Auto-Rebalancer deposit module for Aave V3 and forks with the identical
///         `Pool.supply(asset, amount, onBehalfOf, referralCode)` ABI (Sparklend).
///         The `onBehalfOf` parameter is pinned to the Safe in calldata — aTokens
///         are minted to the Safe.
contract AaveV3DepositModule is BaseDepositModule {
    constructor(address safe_, address pool_, address asset_, address rebalancerBot_)
        BaseDepositModule(safe_, pool_, asset_, rebalancerBot_)
    {}

    function pool() external view returns (address) {
        return target;
    }

    function _buildInnerCall(uint256 amount) internal view override returns (bytes memory) {
        return abi.encodeCall(IAaveV3Pool.supply, (asset, amount, safe, 0));
    }

    function innerSelector() external pure returns (bytes4) {
        return IAaveV3Pool.supply.selector;
    }
}
