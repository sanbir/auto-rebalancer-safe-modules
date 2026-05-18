// SPDX-License-Identifier: MIT
pragma solidity 0.8.25;

import {BaseWithdrawalModule} from "../base/BaseWithdrawalModule.sol";
import {IAaveV3Pool} from "../interfaces/IAaveV3Pool.sol";

/// @title AaveV3WithdrawalModule
/// @notice Auto-Rebalancer withdrawal module for Aave V3 / Sparklend.
///         `to` is pinned to the Safe. `amount` is in UNDERLYING;
///         `type(uint256).max` triggers Aave's "withdraw the full aToken-backed
///         balance" semantics.
contract AaveV3WithdrawalModule is BaseWithdrawalModule {
    constructor(address safe_, address pool_, address asset_, address rebalancerBot_)
        BaseWithdrawalModule(safe_, pool_, asset_, rebalancerBot_)
    {}

    function pool() external view returns (address) {
        return target;
    }

    function _buildInnerCall(uint256 amount) internal view override returns (bytes memory) {
        return abi.encodeCall(IAaveV3Pool.withdraw, (asset, amount, safe));
    }

    function innerSelector() external pure returns (bytes4) {
        return IAaveV3Pool.withdraw.selector;
    }
}
