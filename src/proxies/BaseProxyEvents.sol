// SPDX-License-Identifier: MIT
pragma solidity 0.8.25;

/// @title BaseProxyEvents
/// @notice Events shared by all per-protocol singleton proxies.
library BaseProxyEvents {
    event TargetWhitelist(address indexed target, address indexed asset);
    event TargetRemove(address indexed target, address indexed asset);
    event FeeRecipientUpdate(address indexed newFeeRecipient);
    event FeeUpdate(uint256 indexed newFee);

    event Deposit(address indexed user, address indexed target, address indexed asset, uint256 assets, uint256 shares);
    event Withdraw(
        address indexed user, address indexed target, address indexed asset, uint256 assets, uint256 sharesOrAtokens
    );
    event Reallocate(
        address indexed user,
        address indexed fromTarget,
        address indexed toTarget,
        address asset,
        uint256 sharesIn,
        uint256 netAssets,
        uint256 newAssetsDeposited,
        uint256 newShares,
        uint256 feePaid
    );
    event RequestRedeem(
        address indexed user, address indexed target, uint256 shares, uint256 escrowShares, uint256 requestId
    );
    event RemoveShares(address indexed user, address indexed target, uint256 shares, uint256 sharesReturned);
    event WithdrawalRequest(
        address indexed user, address indexed target, uint256 stEthAmount, uint256 firstRequestId, uint256 nftCount
    );
}
