// SPDX-License-Identifier: MIT
pragma solidity 0.8.25;

import {BaseWithdrawalModule} from "./BaseWithdrawalModule.sol";
import {IERC4626Min} from "../interfaces/IERC4626Min.sol";

/// @title Erc4626WithdrawalModule
/// @notice Concrete `BaseWithdrawalModule` for any standard ERC-4626 vault.
/// @dev    Inner call: `IERC4626.redeem(shares, safe, safe)` — receiver and owner are
///         both pinned to the Safe.
///
///         `amount` semantics:
///           - `amount == type(uint256).max` → redeem the Safe's full share balance.
///           - `amount == specific`          → redeem that many SHARES (not assets).
contract Erc4626WithdrawalModule is BaseWithdrawalModule {
    constructor(address safe_, address vault_, address asset_, address rebalancerBot_)
        BaseWithdrawalModule(safe_, vault_, asset_, rebalancerBot_)
    {}

    function _buildInnerCall(uint256 amount) internal view virtual override returns (bytes memory) {
        uint256 shares = amount == type(uint256).max ? IERC4626Min(target).balanceOf(safe) : amount;
        return abi.encodeCall(IERC4626Min.redeem, (shares, safe, safe));
    }

    function innerSelector() external pure returns (bytes4) {
        return IERC4626Min.redeem.selector;
    }
}
