// SPDX-License-Identifier: MIT
pragma solidity 0.8.25;

import {BaseDepositModule} from "./BaseDepositModule.sol";
import {IERC4626Min} from "../interfaces/IERC4626Min.sol";

/// @title Erc4626DepositModule
/// @notice Concrete `BaseDepositModule` for any standard ERC-4626 vault.
/// @dev    Inner call: `IERC4626.deposit(amount, safe)`. Shares are minted to the Safe.
contract Erc4626DepositModule is BaseDepositModule {
    constructor(address safe_, address vault_, address asset_, address rebalancerBot_)
        BaseDepositModule(safe_, vault_, asset_, rebalancerBot_)
    {}

    function _buildInnerCall(uint256 amount) internal view virtual override returns (bytes memory) {
        return abi.encodeCall(IERC4626Min.deposit, (amount, safe));
    }

    function innerSelector() external pure returns (bytes4) {
        return IERC4626Min.deposit.selector;
    }
}
