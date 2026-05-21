// SPDX-License-Identifier: MIT
pragma solidity 0.8.25;

/// @title BaseProxyErrors
/// @notice Custom errors shared by all per-protocol singleton proxies.
library BaseProxyErrors {
    error BaseProxy_ZeroAddress();
    error BaseProxy_ZeroAmount();
    error BaseProxy_ZeroShares();
    error BaseProxy_AssetMismatch();
    error BaseProxy_ArrayLengthMismatch();
    error BaseProxy_FeeExceedsMaximum();
    error BaseProxy_TargetAlreadyWhitelisted(address asset, address target);
    error BaseProxy_TargetNotWhitelisted(address asset, address target);
    error BaseProxy_SameTargetReallocation();
    error BaseProxy_SameBlockReallocation();
    error BaseProxy_InsufficientOutput();
}
