// SPDX-License-Identifier: MIT
pragma solidity 0.8.25;

import {console2} from "forge-std/Test.sol";

import {BaseFork, IERC20Min} from "../BaseFork.t.sol";
import {AaveV3Proxy} from "../../src/proxies/AaveV3Proxy.sol";
import {BaseProxy} from "../../src/proxies/BaseProxy.sol";
import {BaseProxyErrors} from "../../src/proxies/BaseProxyErrors.sol";
import {AaveV3DepositModule} from "../../src/aave-v3/AaveV3DepositModule.sol";
import {AaveV3WithdrawalModule} from "../../src/aave-v3/AaveV3WithdrawalModule.sol";
import {BaseRebalancerModule} from "../../src/base/BaseRebalancerModule.sol";

contract AaveV3Test is BaseFork {
    address constant AAVE_V3_POOL = 0x87870Bca3F3fD6335C3F4ce8392D69350B4fA4E2;
    address constant AUSDC = 0x98C23E9d8f34FEFb1B7BD6a91B7FF122F4e16F5c;
    address constant AUSDT = 0x23878914EFE38d27C4D67Ab83ed1b93A74D4086a;

    AaveV3Proxy internal aaveProxy;

    function setUp() public {
        _baseSetUp();
        vm.label(AAVE_V3_POOL, "Aave.V3.Pool");
        vm.label(AUSDC, "aEthUSDC");
        vm.label(AUSDT, "aEthUSDT");

        vm.prank(PROXY_ADMIN);
        aaveProxy = new AaveV3Proxy(PROXY_ADMIN, FEE_RECIPIENT, "v1");
        vm.label(address(aaveProxy), "AaveV3Proxy");

        // Whitelist (USDC, Pool) and (USDT, Pool).
        vm.startPrank(PROXY_ADMIN);
        aaveProxy.whitelistTarget(USDC, AAVE_V3_POOL);
        aaveProxy.whitelistTarget(USDT, AAVE_V3_POOL);
        vm.stopPrank();
    }

    function test_FullFlow_AaveV3Usdc() public {
        _runRoute(USDC, AUSDC, 100_000e6, "Aave.USDC");
    }

    function test_FullFlow_AaveV3Usdt() public {
        _runRoute(USDT, AUSDT, 100_000e6, "Aave.USDT");
    }

    function _runRoute(address asset_, address aToken, uint256 supplyAmount, string memory label) internal {
        AaveV3DepositModule depositMod =
            new AaveV3DepositModule(address(safe), address(aaveProxy), AAVE_V3_POOL, asset_, REBALANCER_BOT);
        AaveV3WithdrawalModule withdrawMod =
            new AaveV3WithdrawalModule(address(safe), address(aaveProxy), AAVE_V3_POOL, asset_, REBALANCER_BOT);
        _enableModule(address(depositMod));
        _enableModule(address(withdrawMod));

        _fundSafe(asset_, supplyAmount);

        vm.prank(REBALANCER_BOT);
        depositMod.deposit(supplyAmount);

        assertLe(IERC20Min(asset_).balanceOf(address(safe)), 1, "asset deployed");
        uint256 aTokenBal = IERC20Min(aToken).balanceOf(address(safe));
        assertGe(aTokenBal, supplyAmount - 2, "Safe holds ~aTokens");
        console2.log(string.concat("aToken balance (", label, "):"), aTokenBal);

        vm.prank(REBALANCER_BOT);
        uint256 withdrawn = withdrawMod.withdrawAll();
        assertGe(withdrawn, supplyAmount - 2, "withdrew ~all");
        assertLe(IERC20Min(aToken).balanceOf(address(safe)), 1, "aToken ~0");
        console2.log(string.concat("asset after withdraw (", label, "):"), IERC20Min(asset_).balanceOf(address(safe)));
    }

    // -------- Negative paths --------

    function test_RevertWhen_Unauthorised_Deposit() public {
        AaveV3DepositModule depositMod =
            new AaveV3DepositModule(address(safe), address(aaveProxy), AAVE_V3_POOL, USDC, REBALANCER_BOT);
        _enableModule(address(depositMod));
        _fundSafe(USDC, 1_000e6);
        vm.expectRevert(abi.encodeWithSelector(BaseRebalancerModule.NotAuthorized.selector, UNAUTHORISED));
        vm.prank(UNAUTHORISED);
        depositMod.deposit(1_000e6);
    }

    function test_OwnerCanInvokeManualFallback() public {
        AaveV3DepositModule depositMod =
            new AaveV3DepositModule(address(safe), address(aaveProxy), AAVE_V3_POOL, USDC, REBALANCER_BOT);
        _enableModule(address(depositMod));
        _fundSafe(USDC, 1_000e6);
        vm.prank(OWNER);
        depositMod.deposit(1_000e6);
        assertLe(IERC20Min(USDC).balanceOf(address(safe)), 1);
    }

    function test_RevertWhen_ZeroAmount() public {
        AaveV3DepositModule depositMod =
            new AaveV3DepositModule(address(safe), address(aaveProxy), AAVE_V3_POOL, USDC, REBALANCER_BOT);
        _enableModule(address(depositMod));
        vm.expectRevert(BaseRebalancerModule.ZeroAmount.selector);
        vm.prank(REBALANCER_BOT);
        depositMod.deposit(0);
    }

    function test_RevertWhen_DepositNotWhitelisted() public {
        // Deploy a fresh Proxy without whitelisting anything.
        AaveV3Proxy bareProxy = new AaveV3Proxy(PROXY_ADMIN, FEE_RECIPIENT, "v1-bare");
        AaveV3DepositModule depositMod =
            new AaveV3DepositModule(address(safe), address(bareProxy), AAVE_V3_POOL, USDC, REBALANCER_BOT);
        _enableModule(address(depositMod));
        _fundSafe(USDC, 1_000e6);
        // Expect proxy-side TargetNotWhitelisted to bubble up through Safe.
        vm.expectRevert(
            abi.encodeWithSelector(BaseProxyErrors.BaseProxy_TargetNotWhitelisted.selector, USDC, AAVE_V3_POOL)
        );
        vm.prank(REBALANCER_BOT);
        depositMod.deposit(1_000e6);
    }

    function test_RevertWhen_DepositWhenPaused() public {
        vm.prank(PROXY_ADMIN);
        aaveProxy.pause();
        AaveV3DepositModule depositMod =
            new AaveV3DepositModule(address(safe), address(aaveProxy), AAVE_V3_POOL, USDC, REBALANCER_BOT);
        _enableModule(address(depositMod));
        _fundSafe(USDC, 1_000e6);
        // Pausable throws EnforcedPause(); bubble up.
        vm.expectRevert();
        vm.prank(REBALANCER_BOT);
        depositMod.deposit(1_000e6);
    }

    function test_AdminPaths_WhitelistAdminRequiresRole() public {
        vm.expectRevert();
        vm.prank(UNAUTHORISED);
        aaveProxy.whitelistTarget(DAI, AAVE_V3_POOL);
    }

    function test_AdminPaths_FeeCannotExceedMax() public {
        uint256 cap = aaveProxy.MAX_FEE();
        vm.expectRevert(BaseProxyErrors.BaseProxy_FeeExceedsMaximum.selector);
        vm.prank(PROXY_ADMIN);
        aaveProxy.setFee(cap + 1);
    }

    function test_AdminPaths_FeeRecipientUpdate() public {
        address newRecipient = makeAddr("NewFeeRecipient");
        vm.prank(PROXY_ADMIN);
        aaveProxy.setFeeRecipient(newRecipient);
        assertEq(aaveProxy.feeRecipient(), newRecipient);
    }

    function test_AdminPaths_RemoveTargetRevokesAllowance() public {
        // Trigger an allowance accumulation via a deposit + removeTarget.
        AaveV3DepositModule depositMod =
            new AaveV3DepositModule(address(safe), address(aaveProxy), AAVE_V3_POOL, USDC, REBALANCER_BOT);
        _enableModule(address(depositMod));
        _fundSafe(USDC, 1_000e6);
        vm.prank(REBALANCER_BOT);
        depositMod.deposit(1_000e6);
        // After deposit, allowance should be zero (proxy used safeIncreaseAllowance which exposes to zero after pull).
        // Sanity: after removeTarget, the proxy's own approve(pool, 0) is called again.
        vm.prank(PROXY_ADMIN);
        aaveProxy.removeTarget(USDC, AAVE_V3_POOL);
        assertEq(IERC20Min(USDC).allowance(address(aaveProxy), AAVE_V3_POOL), 0);
    }
}

