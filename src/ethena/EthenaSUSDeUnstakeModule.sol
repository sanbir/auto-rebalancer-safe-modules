// SPDX-License-Identifier: MIT
pragma solidity 0.8.25;

import {BaseRebalancerModule} from "../base/BaseRebalancerModule.sol";
import {IStakedUSDe} from "../interfaces/IEthena.sol";

contract EthenaSUSDeUnstakeModule is BaseRebalancerModule {
    error CooldownNotElapsed();
    error NothingToUnstake();

    constructor(address safe_, address sUsde_, address usde_, address rebalancerBot_)
        BaseRebalancerModule(safe_, sUsde_, sUsde_, usde_, rebalancerBot_)
    {
        if (usde_ == address(0)) revert ZeroAddress();
    }

    event Unstaked(address indexed caller, uint256 usdeReceived);

    function unstake() external nonReentrant returns (uint256 usdeReceived) {
        _checkAuthorized();

        (uint104 cooldownEnd, uint152 underlyingAmount) = IStakedUSDe(target).cooldowns(safe);
        if (underlyingAmount == 0) revert NothingToUnstake();
        if (block.timestamp < cooldownEnd) revert CooldownNotElapsed();

        uint256 usdeBefore = _balanceOf(asset, safe);
        _drive(target, abi.encodeCall(IStakedUSDe.unstake, (safe)));
        uint256 usdeAfter = _balanceOf(asset, safe);
        usdeReceived = usdeAfter - usdeBefore;
        emit Unstaked(msg.sender, usdeReceived);
    }
}
