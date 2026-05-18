// SPDX-License-Identifier: MIT
pragma solidity 0.8.25;

import {console2} from "forge-std/Test.sol";

import {BaseFork, IERC20Min} from "../BaseFork.t.sol";
import {MapleDepositModule} from "../../src/maple/MapleDepositModule.sol";
import {MapleRequestRedeemModule} from "../../src/maple/MapleRequestRedeemModule.sol";
import {MapleRedeemModule} from "../../src/maple/MapleRedeemModule.sol";
import {
    IMaplePool,
    IMaplePoolManager,
    IMaplePoolPermissionManager,
    IMapleWithdrawalManagerQueue
} from "../../src/interfaces/IMaplePool.sol";

/// @notice Maple is permissioned: the Safe (the depositor) MUST be lender-bitmap-allowlisted
///         in PoolPermissionManager and the pool delegate MUST mark the Safe in MANUAL
///         withdrawal mode on the WithdrawalManagerQueue. Both are impersonated against
///         the real mainnet contracts.
contract MapleTest is BaseFork {
    address constant SYRUP_USDC_POOL = 0x80ac24aA929eaF5013f6436cdA2a7ba190f5Cc0b;
    address constant SYRUP_USDC_POOL_MANAGER = 0x7aD5fFa5fdF509E30186F4609c2f6269f4B6158F;
    address constant SYRUP_USDC_WM = 0x1bc47a0Dd0FdaB96E9eF982fdf1F34DC6207cfE3;

    address constant SYRUP_USDT_POOL = 0x356B8d89c1e1239Cbbb9dE4815c39A1474d5BA7D;
    address constant SYRUP_USDT_POOL_MANAGER = 0x0cdA32E08B48bFDDbc7eE96B44b09cf286F9E21a;
    address constant SYRUP_USDT_WM = 0x86eBDf902d800F2a82038290B6DBb2A5eE29eB8C;

    address constant POOL_PERMISSION_MANAGER = 0xBe10aDcE8B6E3E02Db384E7FaDA5395DD113D8b3;
    address constant PERMISSIONS_ADMIN = 0x54b130c704919320E17F4F1Ffa4832A91AB29Dca;

    // Bitmap bit 4 (= 0x10) is the deposit permission for syrupUSDC / syrupUSDT.
    uint256 constant DEPOSIT_BITMAP = 0x10;

    function setUp() public {
        _baseSetUp();
        vm.label(SYRUP_USDC_POOL, "syrupUSDC");
        vm.label(SYRUP_USDT_POOL, "syrupUSDT");
        vm.label(SYRUP_USDC_WM, "Maple.WM.USDC");
        vm.label(SYRUP_USDT_WM, "Maple.WM.USDT");
    }

    function test_FullFlow_MapleSyrupUsdc() public {
        _runRoute({
            pool: SYRUP_USDC_POOL,
            poolManager: SYRUP_USDC_POOL_MANAGER,
            wmQueue: SYRUP_USDC_WM,
            asset_: USDC,
            supplyAmount: 100_000e6,
            label: "Maple.USDC"
        });
    }

    function test_FullFlow_MapleSyrupUsdt() public {
        _runRoute({
            pool: SYRUP_USDT_POOL,
            poolManager: SYRUP_USDT_POOL_MANAGER,
            wmQueue: SYRUP_USDT_WM,
            asset_: USDT,
            supplyAmount: 50_000e6,
            label: "Maple.USDT"
        });
    }

    function _runRoute(
        address pool,
        address poolManager,
        address wmQueue,
        address asset_,
        uint256 supplyAmount,
        string memory label
    ) internal {
        MapleDepositModule depositMod = new MapleDepositModule(address(safe), pool, asset_, REBALANCER_BOT);
        MapleRequestRedeemModule requestMod =
            new MapleRequestRedeemModule(address(safe), pool, asset_, REBALANCER_BOT);
        MapleRedeemModule redeemMod = new MapleRedeemModule(address(safe), pool, asset_, REBALANCER_BOT);

        _enableModule(address(depositMod));
        _enableModule(address(requestMod));
        _enableModule(address(redeemMod));

        // Grant Maple deposit permission to the Safe.
        _grantMaplePermission(address(safe));
        // Manual-withdrawal mode so redeem succeeds against `manualSharesAvailable`.
        _setManualWithdrawal(poolManager, wmQueue, address(safe));

        _fundSafe(asset_, supplyAmount);

        // ---- Deposit ----
        vm.prank(REBALANCER_BOT);
        uint256 deposited = depositMod.deposit(supplyAmount);
        assertEq(deposited, supplyAmount, "deposit delta matches");

        uint256 shares = IMaplePool(pool).balanceOf(address(safe));
        assertGt(shares, 0, "Safe holds Maple pool shares");
        console2.log(string.concat("Maple shares (", label, "):"), shares);

        // ---- Request redeem ----
        vm.prank(REBALANCER_BOT);
        uint256 escrow = requestMod.requestRedeem(type(uint256).max);
        assertEq(escrow, shares, "escrow == shares");

        // Maple WM should now own the shares.
        assertEq(IMaplePool(pool).balanceOf(address(safe)), 0, "shares moved to WM");
        uint256 requestId = IMapleWithdrawalManagerQueue(wmQueue).requestIds(address(safe));
        assertGt(requestId, 0, "queue request created");

        // ---- Pool delegate processes the queue (manual mode → records manualSharesAvailable) ----
        _processRedemptions(poolManager, wmQueue, shares);

        uint256 manualAvail = IMapleWithdrawalManagerQueue(wmQueue).manualSharesAvailable(address(safe));
        assertEq(manualAvail, shares, "all shares queued for manual redeem");

        // ---- Redeem (final step, asset returned to Safe) ----
        uint256 assetBefore = IERC20Min(asset_).balanceOf(address(safe));
        vm.prank(REBALANCER_BOT);
        uint256 withdrawn = redeemMod.withdraw(shares);
        uint256 assetAfter = IERC20Min(asset_).balanceOf(address(safe));

        assertEq(assetAfter - assetBefore, withdrawn, "asset delta matches module-reported");
        assertGe(withdrawn, supplyAmount - 2, "redeemed ~= deposited");
        console2.log(string.concat("Safe asset after Maple redeem (", label, "):"), assetAfter);
    }

    function _grantMaplePermission(address lender) internal {
        vm.startPrank(PERMISSIONS_ADMIN);
        address[] memory lenders = new address[](1);
        lenders[0] = lender;
        uint256[] memory bitmaps = new uint256[](1);
        bitmaps[0] = DEPOSIT_BITMAP;
        IMaplePoolPermissionManager(POOL_PERMISSION_MANAGER).setLenderBitmaps(lenders, bitmaps);
        vm.stopPrank();
    }

    function _setManualWithdrawal(address poolManager, address wmQueue, address owner) internal {
        address poolDelegate = IMaplePoolManager(poolManager).poolDelegate();
        vm.prank(poolDelegate);
        IMapleWithdrawalManagerQueue(wmQueue).setManualWithdrawal(owner, true);
    }

    function _processRedemptions(address poolManager, address wmQueue, uint256 shares) internal {
        address poolDelegate = IMaplePoolManager(poolManager).poolDelegate();
        vm.prank(poolDelegate);
        IMapleWithdrawalManagerQueue(wmQueue).processRedemptions(shares);
    }
}
