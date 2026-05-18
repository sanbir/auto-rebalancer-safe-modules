// SPDX-License-Identifier: MIT
pragma solidity 0.8.25;

import {BaseDepositModule} from "../base/BaseDepositModule.sol";
import {IComet} from "../interfaces/IComet.sol";

/// @title CompoundV3DepositModule
/// @notice Uses `Comet.supplyTo(dst, asset, amount)` so the recipient (`dst`) is pinned
///         to the Safe in calldata. Compound V3 returns no value from supply, so the
///         module relies solely on the asset-balance delta as ground truth.
///
///         Mainnet markets:
///           - cUSDCv3 = 0xc3d688B66703497DAA19211EEdff47f25384cdc3 (base = USDC)
///           - cUSDTv3 = 0x3Afdc9BCA9213A35503b077a6072F3D0d5AB0840 (base = USDT)
contract CompoundV3DepositModule is BaseDepositModule {
    constructor(address safe_, address comet_, address asset_, address rebalancerBot_)
        BaseDepositModule(safe_, comet_, asset_, rebalancerBot_)
    {}

    function comet() external view returns (address) {
        return target;
    }

    function _buildInnerCall(uint256 amount) internal view override returns (bytes memory) {
        return abi.encodeCall(IComet.supplyTo, (safe, asset, amount));
    }

    function innerSelector() external pure returns (bytes4) {
        return IComet.supplyTo.selector;
    }
}
