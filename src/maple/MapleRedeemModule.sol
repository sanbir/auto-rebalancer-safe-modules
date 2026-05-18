// SPDX-License-Identifier: MIT
pragma solidity 0.8.25;

import {BaseWithdrawalModule} from "../base/BaseWithdrawalModule.sol";
import {IMaplePool} from "../interfaces/IMaplePool.sol";

/// @title MapleRedeemModule
/// @notice Step 2 of the Maple withdrawal flow: `Pool.redeem(shares, receiver=safe, owner=safe)`.
///         Only succeeds after the pool delegate has called `processRedemptions` on
///         the WithdrawalManagerQueue and the queue is in MANUAL mode for the Safe
///         (i.e. `setManualWithdrawal(safe, true)` was previously executed by the delegate).
///
///         `amount` is in SHARES — must match `manualSharesAvailable(safe)`.
contract MapleRedeemModule is BaseWithdrawalModule {
    constructor(address safe_, address maplePool_, address asset_, address rebalancerBot_)
        BaseWithdrawalModule(safe_, maplePool_, asset_, rebalancerBot_)
    {}

    function _buildInnerCall(uint256 amount) internal view override returns (bytes memory) {
        return abi.encodeCall(IMaplePool.redeem, (amount, safe, safe));
    }

    function innerSelector() external pure returns (bytes4) {
        return IMaplePool.redeem.selector;
    }
}
