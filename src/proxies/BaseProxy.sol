// SPDX-License-Identifier: MIT
pragma solidity 0.8.25;

import {AccessControl} from "@openzeppelin/contracts/access/AccessControl.sol";
import {Pausable} from "@openzeppelin/contracts/utils/Pausable.sol";
import {ReentrancyGuard} from "@openzeppelin/contracts/utils/ReentrancyGuard.sol";
import {SafeERC20} from "@openzeppelin/contracts/token/ERC20/utils/SafeERC20.sol";
import {IERC20} from "@openzeppelin/contracts/token/ERC20/IERC20.sol";
import {Math} from "@openzeppelin/contracts/utils/math/Math.sol";

import {BaseProxyErrors} from "./BaseProxyErrors.sol";
import {BaseProxyEvents} from "./BaseProxyEvents.sol";

/// @title BaseProxy
/// @notice Shared scaffolding for the per-protocol singleton execution proxies
///         used by the Auto-Rebalancer. Concrete proxies (AaveV3Proxy,
///         CompoundV3Proxy, Erc4626Proxy, MapleRedemptionProxy,
///         LidoStEthWithdrawalProxy) inherit this for whitelist + pause +
///         reentrancy + same-block + fee + role machinery.
///
///         Architectural notes:
///           - One Proxy per protocol family, shared by every user Safe.
///           - The Proxy never holds user funds in steady state; it pulls
///             from `msg.sender` (the Safe) and forwards to the underlying
///             protocol with the recipient pinned to `msg.sender`. Receipt
///             tokens (aTokens, ERC-4626 shares, Comet base balance) are
///             held by the user Safe directly.
///           - Whitelist gates: an `(asset, target)` pair must be admin-
///             approved before deposit / withdraw / reallocate succeeds.
///           - Routing fee is charged on `reallocate` only (matching Rosetta's
///             MorphoProxy economic model). Deposits and standalone
///             withdrawals do not pay the fee.
///           - Same-block guard: deposit / reallocate from the same
///             `(asset, user)` pair revert if they recur within the same
///             block — neutralises a class of flash-loan-priced
///             rebalance sandwich attacks against AMM-priced share-value
///             vaults.
abstract contract BaseProxy is AccessControl, Pausable, ReentrancyGuard {
    using SafeERC20 for IERC20;
    using Math for uint256;

    /// @notice Role allowed to add / remove `(asset, target)` whitelist entries.
    bytes32 public constant WHITELISTER_ROLE = keccak256("WHITELISTER_ROLE");

    /// @notice Role allowed to set `fee` and `feeRecipient`.
    bytes32 public constant FEE_MANAGER_ROLE = keccak256("FEE_MANAGER_ROLE");

    /// @notice Role allowed to `pause` / `unpause` user-facing entry functions.
    bytes32 public constant PAUSER_ROLE = keccak256("PAUSER_ROLE");

    /// @notice WAD scaling constant for fee math.
    uint256 public constant WAD = 1e18;

    /// @notice Immutable upper bound on the routing fee (0.1 %).
    uint256 public immutable MAX_FEE = 1e15;

    /// @notice Routing fee in WAD (default 0.0001 % = `1e12 / 1e18`).
    uint256 public fee = 1e12;

    /// @notice Address that receives routing fees.
    address public feeRecipient;

    /// @notice Asset → target → whitelisted? mapping.
    mapping(address => mapping(address => bool)) public assetTargetWhitelist;

    /// @notice Asset → user → last-action timestamp for same-block guard.
    mapping(address => mapping(address => uint256)) public lastActionTimestamp;

    /// @notice Human-readable version string.
    string public version;

    constructor(address admin_, address initialFeeRecipient_, string memory version_) {
        if (admin_ == address(0) || initialFeeRecipient_ == address(0)) {
            revert BaseProxyErrors.BaseProxy_ZeroAddress();
        }
        _grantRole(DEFAULT_ADMIN_ROLE, admin_);
        _grantRole(WHITELISTER_ROLE, admin_);
        _grantRole(FEE_MANAGER_ROLE, admin_);
        _grantRole(PAUSER_ROLE, admin_);
        feeRecipient = initialFeeRecipient_;
        version = version_;
        emit BaseProxyEvents.FeeRecipientUpdate(initialFeeRecipient_);
    }

    // ----------------------------------------------------------
    // Whitelist admin
    // ----------------------------------------------------------

    function whitelistTarget(address asset, address target) external onlyRole(WHITELISTER_ROLE) {
        _whitelistTarget(asset, target);
    }

    function removeTarget(address asset, address target) external onlyRole(WHITELISTER_ROLE) {
        _removeTarget(asset, target);
    }

    function batchWhitelistTargets(address[] calldata assets, address[] calldata targets)
        external
        onlyRole(WHITELISTER_ROLE)
    {
        uint256 length = assets.length;
        if (length != targets.length) revert BaseProxyErrors.BaseProxy_ArrayLengthMismatch();
        for (uint256 i = 0; i < length;) {
            _whitelistTarget(assets[i], targets[i]);
            unchecked {
                ++i;
            }
        }
    }

    function batchRemoveTargets(address[] calldata assets, address[] calldata targets)
        external
        onlyRole(WHITELISTER_ROLE)
    {
        uint256 length = assets.length;
        if (length != targets.length) revert BaseProxyErrors.BaseProxy_ArrayLengthMismatch();
        for (uint256 i = 0; i < length;) {
            _removeTarget(assets[i], targets[i]);
            unchecked {
                ++i;
            }
        }
    }

    function _whitelistTarget(address asset, address target) internal {
        if (asset == address(0) || target == address(0)) revert BaseProxyErrors.BaseProxy_ZeroAddress();
        if (assetTargetWhitelist[asset][target]) {
            revert BaseProxyErrors.BaseProxy_TargetAlreadyWhitelisted(asset, target);
        }
        _verifyAssetTargetBinding(asset, target);
        assetTargetWhitelist[asset][target] = true;
        emit BaseProxyEvents.TargetWhitelist(target, asset);
    }

    function _removeTarget(address asset, address target) internal {
        if (asset == address(0) || target == address(0)) revert BaseProxyErrors.BaseProxy_ZeroAddress();
        if (!assetTargetWhitelist[asset][target]) {
            revert BaseProxyErrors.BaseProxy_TargetNotWhitelisted(asset, target);
        }
        // Revoke any residual proxy-side allowance to the target to defang
        // a delisted but still-callable counterparty.
        IERC20(asset).forceApprove(target, 0);
        assetTargetWhitelist[asset][target] = false;
        emit BaseProxyEvents.TargetRemove(target, asset);
    }

    /// @notice Derived proxy: assert that `target` actually accepts `asset`
    ///         (e.g. `IERC4626(target).asset() == asset` for a vault).
    function _verifyAssetTargetBinding(address asset, address target) internal view virtual;

    // ----------------------------------------------------------
    // Fee admin
    // ----------------------------------------------------------

    function setFeeRecipient(address newFeeRecipient) external onlyRole(FEE_MANAGER_ROLE) {
        if (newFeeRecipient == address(0)) revert BaseProxyErrors.BaseProxy_ZeroAddress();
        feeRecipient = newFeeRecipient;
        emit BaseProxyEvents.FeeRecipientUpdate(newFeeRecipient);
    }

    function setFee(uint256 newFee) external onlyRole(DEFAULT_ADMIN_ROLE) {
        if (newFee > MAX_FEE) revert BaseProxyErrors.BaseProxy_FeeExceedsMaximum();
        fee = newFee;
        emit BaseProxyEvents.FeeUpdate(newFee);
    }

    // ----------------------------------------------------------
    // Pause admin
    // ----------------------------------------------------------

    function pause() external onlyRole(PAUSER_ROLE) {
        _pause();
    }

    function unpause() external onlyRole(PAUSER_ROLE) {
        _unpause();
    }

    // ----------------------------------------------------------
    // Helpers used by derived proxies
    // ----------------------------------------------------------

    function _requireWhitelisted(address asset, address target) internal view {
        if (!assetTargetWhitelist[asset][target]) {
            revert BaseProxyErrors.BaseProxy_TargetNotWhitelisted(asset, target);
        }
    }

    function _enforceSameBlockGuard(address asset, address user) internal {
        if (lastActionTimestamp[asset][user] == block.timestamp) {
            revert BaseProxyErrors.BaseProxy_SameBlockReallocation();
        }
        lastActionTimestamp[asset][user] = block.timestamp;
    }

    function _calculateFee(uint256 amount) internal view returns (uint256) {
        return amount.mulDiv(fee, WAD, Math.Rounding.Floor);
    }
}
