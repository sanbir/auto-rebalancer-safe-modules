// SPDX-License-Identifier: MIT
pragma solidity 0.8.25;

import {BaseRebalancerModule} from "../base/BaseRebalancerModule.sol";
import {IStakedUSDe} from "../interfaces/IEthena.sol";

/// @title EthenaSUSDeUnstakeModule
/// @notice Step 2 of the Ethena withdrawal: claim USDe from the silo after the
///         cooldown elapses. Pins the unstake `receiver` to the Safe in calldata.
contract EthenaSUSDeUnstakeModule is BaseRebalancerModule {
    event SUSDeUnstaked(address indexed caller, uint256 usdeReceived);

    error CooldownNotElapsed();
    error NothingToUnstake();

    constructor(address safe_, address sUsde_, address usde_, address rebalancerBot_)
        BaseRebalancerModule(safe_, sUsde_, usde_, rebalancerBot_)
    {
        if (usde_ == address(0)) revert ZeroAddress();
    }

    /// @notice Claim the USDe queued by an earlier `cooldown(...)` call.
    /// @return usdeReceived Increase in the Safe's USDe balance.
    function unstake() external returns (uint256 usdeReceived) {
        _checkAuthorized();

        (uint104 cooldownEnd, uint152 underlyingAmount) = IStakedUSDe(target).cooldowns(safe);
        if (underlyingAmount == 0) revert NothingToUnstake();
        if (block.timestamp < cooldownEnd) revert CooldownNotElapsed();

        uint256 usdeBefore = _balanceOf(asset, safe);
        _drive(target, abi.encodeCall(IStakedUSDe.unstake, (safe)));
        uint256 usdeAfter = _balanceOf(asset, safe);

        if (usdeAfter <= usdeBefore) revert SafeCallFailed();
        usdeReceived = usdeAfter - usdeBefore;

        emit SUSDeUnstaked(msg.sender, usdeReceived);
    }

    function innerSelector() external pure returns (bytes4) {
        return IStakedUSDe.unstake.selector;
    }
}
