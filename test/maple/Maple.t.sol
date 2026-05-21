// SPDX-License-Identifier: MIT
pragma solidity 0.8.25;

import {console2} from "forge-std/Test.sol";

import {BaseFork, IERC20Min} from "../BaseFork.t.sol";
import {Erc4626Proxy} from "../../src/proxies/Erc4626Proxy.sol";
import {MapleRedemptionProxy} from "../../src/proxies/MapleRedemptionProxy.sol";
import {MapleDepositModule} from "../../src/maple/MapleDepositModule.sol";
import {MapleRequestRedeemModule} from "../../src/maple/MapleRequestRedeemModule.sol";
import {MapleRedeemModule} from "../../src/maple/MapleRedeemModule.sol";
import {
    IMaplePool,
    IMaplePoolManager,
    IMaplePoolPermissionManager,
    IMapleWithdrawalManagerQueue
} from "../../src/interfaces/IMaplePool.sol";

/// @notice Maple has an off-chain permission step: PERMISSIONS_ADMIN must
///         lender-bitmap-allowlist the Safe + MapleRedemptionProxy.
///         Pool delegate must put the proxy in manual-withdrawal mode and
///         later call processRedemptions.
contract MapleTest is BaseFork {
    address constant SYRUP_USDC_POOL = 0x80ac24aA929eaF5013f6436cdA2a7ba190f5Cc0b;
    address constant SYRUP_USDC_POOL_MANAGER = 0x7aD5fFa5fdF509E30186F4609c2f6269f4B6158F;
    address constant SYRUP_USDC_WM = 0x1bc47a0Dd0FdaB96E9eF982fdf1F34DC6207cfE3;

    address constant POOL_PERMISSION_MANAGER = 0xBe10aDcE8B6E3E02Db384E7FaDA5395DD113D8b3;
    address constant PERMISSIONS_ADMIN = 0x54b130c704919320E17F4F1Ffa4832A91AB29Dca;
    uint256 constant DEPOSIT_BITMAP = 0x10;

    Erc4626Proxy internal depProxy;
    MapleRedemptionProxy internal redProxy;

    function setUp() public {
        _baseSetUp();
        vm.label(SYRUP_USDC_POOL, "syrupUSDC");

        depProxy = new Erc4626Proxy(PROXY_ADMIN, FEE_RECIPIENT, "v1");
        redProxy = new MapleRedemptionProxy(PROXY_ADMIN, FEE_RECIPIENT, "v1");
        vm.startPrank(PROXY_ADMIN);
        depProxy.whitelistTarget(USDC, SYRUP_USDC_POOL);
        redProxy.whitelistTarget(USDC, SYRUP_USDC_POOL);
        vm.stopPrank();
    }

    function test_FullFlow_MapleSyrupUsdc() public {
        MapleDepositModule dep =
            new MapleDepositModule(address(safe), address(depProxy), SYRUP_USDC_POOL, USDC, REBALANCER_BOT);
        MapleRequestRedeemModule req =
            new MapleRequestRedeemModule(address(safe), address(redProxy), SYRUP_USDC_POOL, USDC, REBALANCER_BOT);
        MapleRedeemModule red =
            new MapleRedeemModule(address(safe), address(redProxy), SYRUP_USDC_POOL, USDC, REBALANCER_BOT);
        _enableModule(address(dep));
        _enableModule(address(req));
        _enableModule(address(red));

        // Off-chain permission: lender-bitmap the Safe AND the redemption proxy.
        _grantMaplePermission(address(safe));
        _grantMaplePermission(address(redProxy));
        // Pool delegate marks the redemption proxy MANUAL.
        _setManualWithdrawal(SYRUP_USDC_POOL_MANAGER, SYRUP_USDC_WM, address(redProxy));

        uint256 supplyAmount = 100_000e6;
        _fundSafe(USDC, supplyAmount);

        // Deposit
        vm.prank(REBALANCER_BOT);
        dep.deposit(supplyAmount);
        uint256 shares = IMaplePool(SYRUP_USDC_POOL).balanceOf(address(safe));
        assertGt(shares, 0);
        console2.log("Maple shares:", shares);

        // Request redeem
        vm.prank(REBALANCER_BOT);
        req.requestRedeem(shares);
        assertEq(IMaplePool(SYRUP_USDC_POOL).balanceOf(address(safe)), 0);
        // The redemption proxy now owns the queue request.
        uint256 reqId = IMapleWithdrawalManagerQueue(SYRUP_USDC_WM).requestIds(address(redProxy));
        assertGt(reqId, 0, "queue request created");

        // Pool delegate processes the queue → records manualSharesAvailable for the proxy.
        _processRedemptions(SYRUP_USDC_POOL_MANAGER, SYRUP_USDC_WM, shares);
        uint256 manualAvail = IMapleWithdrawalManagerQueue(SYRUP_USDC_WM).manualSharesAvailable(address(redProxy));
        assertEq(manualAvail, shares);

        // Redeem
        uint256 before_ = IERC20Min(USDC).balanceOf(address(safe));
        vm.prank(REBALANCER_BOT);
        red.redeem(shares);
        uint256 afterBal = IERC20Min(USDC).balanceOf(address(safe));
        assertGe(afterBal - before_, supplyAmount - 2);
        console2.log("Safe USDC after Maple redeem:", afterBal);
    }

    function _grantMaplePermission(address lender) internal {
        vm.startPrank(PERMISSIONS_ADMIN);
        address[] memory ls = new address[](1);
        ls[0] = lender;
        uint256[] memory bms = new uint256[](1);
        bms[0] = DEPOSIT_BITMAP;
        IMaplePoolPermissionManager(POOL_PERMISSION_MANAGER).setLenderBitmaps(ls, bms);
        vm.stopPrank();
    }

    function _setManualWithdrawal(address poolManager, address wm, address owner_) internal {
        address pd = IMaplePoolManager(poolManager).poolDelegate();
        vm.prank(pd);
        IMapleWithdrawalManagerQueue(wm).setManualWithdrawal(owner_, true);
    }

    function _processRedemptions(address poolManager, address wm, uint256 shares) internal {
        address pd = IMaplePoolManager(poolManager).poolDelegate();
        vm.prank(pd);
        IMapleWithdrawalManagerQueue(wm).processRedemptions(shares);
    }
}
