// SPDX-License-Identifier: MIT
pragma solidity 0.8.25;

import {BaseRebalancerModule} from "./BaseRebalancerModule.sol";
import {Erc4626Proxy} from "../proxies/Erc4626Proxy.sol";

interface IERC20Min {
    function approve(address, uint256) external returns (bool);
}

/// @title Erc4626WithdrawalModule
/// @notice Generic ERC-4626 redeem module. Safe approves the proxy on the
///         vault's share-ERC-20 and calls `Erc4626Proxy.redeem` which burns
///         from `owner=Safe` and routes underlying back to Safe.
contract Erc4626WithdrawalModule is BaseRebalancerModule {
    constructor(address safe_, address proxy_, address vault_, address asset_, address rebalancerBot_)
        BaseRebalancerModule(safe_, proxy_, vault_, asset_, rebalancerBot_)
    {
        if (asset_ == address(0)) revert ZeroAddress();
    }

    event WithdrawalForwarded(address indexed caller, uint256 shares, uint256 assetsReturned);

    function redeem(uint256 shares) external nonReentrant returns (uint256 assetsReturned) {
        return _redeem(shares);
    }

    function redeemAll() external nonReentrant returns (uint256 assetsReturned) {
        return _redeem(_balanceOf(target, safe));
    }

    function _redeem(uint256 shares) internal returns (uint256 assetsReturned) {
        _checkAuthorized();
        if (shares == 0) revert ZeroAmount();

        uint256 assetBefore = _balanceOf(asset, safe);

        _drive(target, abi.encodeCall(IERC20Min.approve, (proxy, 0)));
        _drive(target, abi.encodeCall(IERC20Min.approve, (proxy, shares)));
        _drive(proxy, abi.encodeCall(Erc4626Proxy.redeem, (asset, target, shares)));
        _drive(target, abi.encodeCall(IERC20Min.approve, (proxy, 0)));

        uint256 assetAfter = _balanceOf(asset, safe);
        assetsReturned = assetAfter - assetBefore;
        emit WithdrawalForwarded(msg.sender, shares, assetsReturned);
    }
}
