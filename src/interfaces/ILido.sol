// SPDX-License-Identifier: MIT
pragma solidity 0.8.25;

/// @notice Minimal Lido stETH surface used by the deposit module.
/// @dev    Verified against the live stETH at 0xae7ab96520DE3A18E5e111B5EaAb095312D7fE84.
///
///         `submit(referral)` is payable: the Safe sends `value` ETH and is credited
///         with stETH at the current pooledEth/totalShares ratio. The caller receives
///         the shares; for the Auto-Rebalancer modules the caller is the Safe.
interface IStETH {
    /// @notice Stake `msg.value` ETH and mint stETH (shares) to `msg.sender`.
    /// @return Number of shares minted (NOT stETH balance — stETH is a rebasing token).
    function submit(address _referral) external payable returns (uint256);

    /// @notice Daily quota that the Lido staking router will accept. 0 means staking paused.
    function getCurrentStakeLimit() external view returns (uint256);

    function getPooledEthByShares(uint256 _sharesAmount) external view returns (uint256);
    function getSharesByPooledEth(uint256 _ethAmount) external view returns (uint256);

    function balanceOf(address account) external view returns (uint256);
    function sharesOf(address account) external view returns (uint256);
    function approve(address spender, uint256 amount) external returns (bool);
}

/// @notice Lido v2 WithdrawalQueueERC721. Verified against the live deployment at
///         0x889edC2eDab5f40e902b864aD4d7AdE8E412F9B1.
///
///         Flow:
///           1. Owner calls `requestWithdrawals(amounts, owner)` — minting one NFT per request,
///              freezing the corresponding stETH amount.
///           2. Lido protocol oracle finalises the request (1–7 days, off-chain triggered).
///           3. Owner calls `claimWithdrawal(requestId)` or `claimWithdrawals(ids, hints)` —
///              receives ETH at the finalisation share rate.
///
///         The Auto-Rebalancer ships a *request* module only; claim is intentionally a separate
///         flow because finalisation latency is multi-day.
interface ILidoWithdrawalQueue {
    function requestWithdrawals(uint256[] calldata _amounts, address _owner)
        external
        returns (uint256[] memory requestIds);

    function claimWithdrawal(uint256 _requestId) external;
    function claimWithdrawals(uint256[] calldata _requestIds, uint256[] calldata _hints) external;

    function getLastRequestId() external view returns (uint256);
    function getLastFinalizedRequestId() external view returns (uint256);

    function balanceOf(address owner) external view returns (uint256);
    function ownerOf(uint256 tokenId) external view returns (address);
    function getWithdrawalRequests(address _owner) external view returns (uint256[] memory requestsIds);

    /// @notice Min/max single-request size, per Lido protocol parameters.
    function MIN_STETH_WITHDRAWAL_AMOUNT() external view returns (uint256);
    function MAX_STETH_WITHDRAWAL_AMOUNT() external view returns (uint256);
}
