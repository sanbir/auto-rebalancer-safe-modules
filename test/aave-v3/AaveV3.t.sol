// SPDX-License-Identifier: MIT
pragma solidity 0.8.25;

import {console2} from "forge-std/Test.sol";
import {Enum} from "safe-contracts/libraries/Enum.sol";

import {BaseFork, IERC20Min} from "../BaseFork.t.sol";
import {AaveV3DepositModule} from "../../src/aave-v3/AaveV3DepositModule.sol";
import {AaveV3WithdrawalModule} from "../../src/aave-v3/AaveV3WithdrawalModule.sol";
import {BaseRebalancerModule} from "../../src/base/BaseRebalancerModule.sol";

/// @notice Full-cycle Auto-Rebalancer fork tests against live Aave V3 pools.
contract AaveV3Test is BaseFork {
    address constant AAVE_V3_POOL = 0x87870Bca3F3fD6335C3F4ce8392D69350B4fA4E2;
    // aTokens (read from getReserveData in Aave V3 in real life; literals chosen at FORK_BLOCK)
    address constant AUSDC = 0x98C23E9d8f34FEFb1B7BD6a91B7FF122F4e16F5c;
    address constant AUSDT = 0x23878914EFE38d27C4D67Ab83ed1b93A74D4086a;

    AaveV3DepositModule internal usdcDeposit;
    AaveV3WithdrawalModule internal usdcWithdrawal;

    function setUp() public {
        _baseSetUp();
        vm.label(AAVE_V3_POOL, "Aave.V3.Pool");
        vm.label(AUSDC, "aEthUSDC");
        vm.label(AUSDT, "aEthUSDT");
    }

    function test_FullFlow_AaveV3Usdc() public {
        _runRoute({asset_: USDC, aToken: AUSDC, supplyAmount: 100_000e6, label: "Aave.USDC"});
    }

    function test_FullFlow_AaveV3Usdt() public {
        _runRoute({asset_: USDT, aToken: AUSDT, supplyAmount: 100_000e6, label: "Aave.USDT"});
    }

    function _runRoute(address asset_, address aToken, uint256 supplyAmount, string memory label) internal {
        AaveV3DepositModule depositMod = new AaveV3DepositModule(address(safe), AAVE_V3_POOL, asset_, REBALANCER_BOT);
        AaveV3WithdrawalModule withdrawMod =
            new AaveV3WithdrawalModule(address(safe), AAVE_V3_POOL, asset_, REBALANCER_BOT);
        vm.label(address(depositMod), string.concat("AaveV3Deposit.", label));
        vm.label(address(withdrawMod), string.concat("AaveV3Withdrawal.", label));

        _enableModule(address(depositMod));
        _enableModule(address(withdrawMod));

        _fundSafe(asset_, supplyAmount);

        // 1) Rebalancer bot deposits.
        vm.prank(REBALANCER_BOT);
        uint256 deposited = depositMod.deposit(supplyAmount);

        assertEq(deposited, supplyAmount, "deposit delta matches request");
        assertLe(IERC20Min(asset_).balanceOf(address(safe)), 1, "Safe asset deployed");
        uint256 aTokenBal = IERC20Min(aToken).balanceOf(address(safe));
        assertGe(aTokenBal, supplyAmount - 2, "Safe holds ~aTokens");
        console2.log(string.concat("Safe aToken after supply (", label, "):"), aTokenBal);

        // 2) Rebalancer bot withdraws everything.
        uint256 assetBefore = IERC20Min(asset_).balanceOf(address(safe));
        vm.prank(REBALANCER_BOT);
        uint256 withdrawn = withdrawMod.withdrawAll();

        uint256 assetAfter = IERC20Min(asset_).balanceOf(address(safe));
        uint256 aTokenAfter = IERC20Min(aToken).balanceOf(address(safe));

        assertGt(withdrawn, 0, "non-zero withdrawal");
        assertEq(assetAfter - assetBefore, withdrawn, "asset delta = module-reported");
        assertGe(withdrawn, supplyAmount - 2, "withdrew ~all originally supplied");
        assertLe(aTokenAfter, 1, "aToken ~0 after max withdrawal");

        console2.log(string.concat("Safe asset after withdraw (", label, "):"), assetAfter);
    }

    // ----------------------------------------------------------
    // Negative paths
    // ----------------------------------------------------------

    function test_RevertWhen_Unauthorised_Deposit() public {
        AaveV3DepositModule depositMod = new AaveV3DepositModule(address(safe), AAVE_V3_POOL, USDC, REBALANCER_BOT);
        _enableModule(address(depositMod));
        _fundSafe(USDC, 1_000e6);

        vm.expectRevert(abi.encodeWithSelector(BaseRebalancerModule.NotAuthorized.selector, UNAUTHORISED));
        vm.prank(UNAUTHORISED);
        depositMod.deposit(1_000e6);
    }

    function test_OwnerCanInvokeManualFallback() public {
        AaveV3DepositModule depositMod = new AaveV3DepositModule(address(safe), AAVE_V3_POOL, USDC, REBALANCER_BOT);
        _enableModule(address(depositMod));
        _fundSafe(USDC, 1_000e6);

        // OWNER is a Safe owner — the module's `_checkAuthorized` allows this path.
        vm.prank(OWNER);
        uint256 deposited = depositMod.deposit(1_000e6);
        assertEq(deposited, 1_000e6);
    }

    function test_RevertWhen_DepositZeroAmount() public {
        AaveV3DepositModule depositMod = new AaveV3DepositModule(address(safe), AAVE_V3_POOL, USDC, REBALANCER_BOT);
        _enableModule(address(depositMod));
        vm.expectRevert(BaseRebalancerModule.ZeroAmount.selector);
        vm.prank(REBALANCER_BOT);
        depositMod.deposit(0);
    }

    function test_RevertWhen_DepositInsufficientBalance() public {
        AaveV3DepositModule depositMod = new AaveV3DepositModule(address(safe), AAVE_V3_POOL, USDC, REBALANCER_BOT);
        _enableModule(address(depositMod));
        // No funding.
        vm.expectRevert(BaseRebalancerModule.InsufficientBalance.selector);
        vm.prank(REBALANCER_BOT);
        depositMod.deposit(1_000e6);
    }

    function test_ImmutablesWiredCorrectly() public {
        AaveV3DepositModule depositMod = new AaveV3DepositModule(address(safe), AAVE_V3_POOL, USDC, REBALANCER_BOT);
        assertEq(depositMod.safe(), address(safe));
        assertEq(depositMod.target(), AAVE_V3_POOL);
        assertEq(depositMod.asset(), USDC);
        assertEq(depositMod.rebalancerBot(), REBALANCER_BOT);
        assertEq(depositMod.pool(), AAVE_V3_POOL);
    }
}
