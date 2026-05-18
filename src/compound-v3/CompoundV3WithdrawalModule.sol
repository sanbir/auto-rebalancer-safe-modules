// SPDX-License-Identifier: MIT
pragma solidity 0.8.25;

import {BaseWithdrawalModule} from "../base/BaseWithdrawalModule.sol";
import {IComet} from "../interfaces/IComet.sol";

/// @title CompoundV3WithdrawalModule
/// @notice `Comet.withdrawTo(to, asset, amount)` pins the recipient in calldata.
///         `type(uint256).max` triggers Comet's "the entire base balance of the
///         caller" semantics.
contract CompoundV3WithdrawalModule is BaseWithdrawalModule {
    constructor(address safe_, address comet_, address asset_, address rebalancerBot_)
        BaseWithdrawalModule(safe_, comet_, asset_, rebalancerBot_)
    {}

    function comet() external view returns (address) {
        return target;
    }

    function _buildInnerCall(uint256 amount) internal view override returns (bytes memory) {
        return abi.encodeCall(IComet.withdrawTo, (safe, asset, amount));
    }

    function innerSelector() external pure returns (bytes4) {
        return IComet.withdrawTo.selector;
    }
}
