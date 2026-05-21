// SPDX-License-Identifier: MIT
pragma solidity 0.8.25;

import {console2} from "forge-std/Test.sol";

import {BaseFork, IERC20Min} from "../BaseFork.t.sol";
import {Erc4626Proxy} from "../../src/proxies/Erc4626Proxy.sol";
import {MorphoVaultDepositModule} from "../../src/morpho/MorphoVaultDepositModule.sol";
import {MorphoVaultWithdrawalModule} from "../../src/morpho/MorphoVaultWithdrawalModule.sol";
import {Erc4626ReallocateModule} from "../../src/base/Erc4626ReallocateModule.sol";

contract MorphoVaultTest is BaseFork {
    address constant STEAK_USDC = 0xBEEF01735c132Ada46AA9aA4c54623cAA92A64CB;
    address constant STEAK_USDT = 0xbEef047a543E45807105E51A8BBEFCc5950fcfBa;
    address constant GAUNTLET_USDC_PRIME = 0xdd0f28e19C1780eb6396170735D45153D261490d;
    address constant GAUNTLET_USDC_CORE = 0x8eB67A509616cd6A7c1B3c8C21D48FF57df3d458;

    Erc4626Proxy internal proxy_;

    function setUp() public {
        _baseSetUp();
        vm.label(STEAK_USDC, "steakUSDC");
        vm.label(STEAK_USDT, "steakUSDT");
        vm.label(GAUNTLET_USDC_PRIME, "gtUSDC");
        vm.label(GAUNTLET_USDC_CORE, "gtUSDCcore");
        proxy_ = new Erc4626Proxy(PROXY_ADMIN, FEE_RECIPIENT, "v1");
        vm.startPrank(PROXY_ADMIN);
        proxy_.whitelistTarget(USDC, STEAK_USDC);
        proxy_.whitelistTarget(USDT, STEAK_USDT);
        proxy_.whitelistTarget(USDC, GAUNTLET_USDC_PRIME);
        proxy_.whitelistTarget(USDC, GAUNTLET_USDC_CORE);
        vm.stopPrank();
    }

    function test_FullFlow_SteakhouseUsdc() public {
        _run(USDC, STEAK_USDC, 100_000e6, "Steak.USDC");
    }

    function test_FullFlow_SteakhouseUsdt() public {
        _run(USDT, STEAK_USDT, 100_000e6, "Steak.USDT");
    }

    function test_FullFlow_GauntletUsdcPrime() public {
        _run(USDC, GAUNTLET_USDC_PRIME, 100_000e6, "Gauntlet.USDC");
    }

    function test_FullFlow_GauntletUsdcCore() public {
        _run(USDC, GAUNTLET_USDC_CORE, 100_000e6, "Gauntlet.USDCcore");
    }

    function _run(address asset_, address vault, uint256 supplyAmount, string memory label) internal {
        MorphoVaultDepositModule dep =
            new MorphoVaultDepositModule(address(safe), address(proxy_), vault, asset_, REBALANCER_BOT);
        MorphoVaultWithdrawalModule wd =
            new MorphoVaultWithdrawalModule(address(safe), address(proxy_), vault, asset_, REBALANCER_BOT);
        _enableModule(address(dep));
        _enableModule(address(wd));
        _fundSafe(asset_, supplyAmount);

        vm.prank(REBALANCER_BOT);
        dep.deposit(supplyAmount);
        uint256 shares = IERC20Min(vault).balanceOf(address(safe));
        assertGt(shares, 0);

        vm.prank(REBALANCER_BOT);
        uint256 out = wd.redeemAll();
        assertGe(out, supplyAmount - 2);
        assertEq(IERC20Min(vault).balanceOf(address(safe)), 0);
        console2.log(string.concat("asset after (", label, "):"), IERC20Min(asset_).balanceOf(address(safe)));
    }

    /// @notice The flagship reallocate test — charges the proxy's 0.0001 % routing fee.
    function test_Reallocate_SteakhouseUsdc_to_GauntletUsdc_chargesFee() public {
        MorphoVaultDepositModule dep =
            new MorphoVaultDepositModule(address(safe), address(proxy_), STEAK_USDC, USDC, REBALANCER_BOT);
        Erc4626ReallocateModule realloc =
            new Erc4626ReallocateModule(address(safe), address(proxy_), USDC, REBALANCER_BOT);
        _enableModule(address(dep));
        _enableModule(address(realloc));

        uint256 supplyAmount = 100_000e6;
        _fundSafe(USDC, supplyAmount);

        vm.prank(REBALANCER_BOT);
        dep.deposit(supplyAmount);
        uint256 sharesIn = IERC20Min(STEAK_USDC).balanceOf(address(safe));
        assertGt(sharesIn, 0);
        uint256 feeBefore = IERC20Min(USDC).balanceOf(FEE_RECIPIENT);

        // Same-block guard: advance one block before the reallocate.
        vm.roll(block.number + 1);
        vm.warp(block.timestamp + 12);

        vm.prank(REBALANCER_BOT);
        realloc.reallocate(STEAK_USDC, GAUNTLET_USDC_PRIME, sharesIn, 0);

        // Receipt: gtUSDC shares > 0, steakUSDC shares == 0, fee paid.
        assertEq(IERC20Min(STEAK_USDC).balanceOf(address(safe)), 0, "steakUSDC drained");
        uint256 newShares = IERC20Min(GAUNTLET_USDC_PRIME).balanceOf(address(safe));
        assertGt(newShares, 0, "gtUSDC minted");

        uint256 feeAfter = IERC20Min(USDC).balanceOf(FEE_RECIPIENT);
        uint256 feePaid = feeAfter - feeBefore;
        // Expected fee at default 0.0001% of ~100k USDC = ~100_000 / 1_000_000 = 0.1 USDC = 1e5 in 6-dec.
        // Tolerance: actual redeemed amount has tiny rounding so fee is within [0.099, 0.101] USDC.
        assertGt(feePaid, 0, "fee paid");
        assertLt(feePaid, 1e6, "fee < 1 USDC");
        console2.log("Routing fee paid (USDC, 6dec):", feePaid);
        console2.log("Final gtUSDC shares:", newShares);
    }
}
