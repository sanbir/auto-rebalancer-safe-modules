// SPDX-License-Identifier: MIT
pragma solidity 0.8.25;

/// @notice Minimal Aave V3 Pool surface used by deposit + withdrawal modules.
/// @dev    Sparklend forks Aave V3 verbatim, so the same selectors apply.
///         Verified against the live Pool at 0x87870Bca3F3fD6335C3F4ce8392D69350B4fA4E2 (Aave V3)
///         and 0xC13e21B648A5Ee794902342038FF3aDAB66BE987 (Sparklend).
interface IAaveV3Pool {
    function supply(address asset, uint256 amount, address onBehalfOf, uint16 referralCode) external;
    function withdraw(address asset, uint256 amount, address to) external returns (uint256);

    function getReserveData(address asset)
        external
        view
        returns (
            uint256 configuration,
            uint128 liquidityIndex,
            uint128 currentLiquidityRate,
            uint128 variableBorrowIndex,
            uint128 currentVariableBorrowRate,
            uint128 currentStableBorrowRate,
            uint40 lastUpdateTimestamp,
            uint16 id,
            address aTokenAddress,
            address stableDebtTokenAddress,
            address variableDebtTokenAddress,
            address interestRateStrategyAddress,
            uint128 accruedToTreasury,
            uint128 unbacked,
            uint128 isolationModeTotalDebt
        );
}
