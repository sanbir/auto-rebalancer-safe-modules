// SPDX-License-Identifier: MIT
pragma solidity 0.8.25;

import {console2} from "forge-std/Test.sol";

import {BaseFork, IERC20Min} from "../BaseFork.t.sol";
import {MorphoVaultDepositModule} from "../../src/morpho/MorphoVaultDepositModule.sol";
import {MorphoVaultWithdrawalModule} from "../../src/morpho/MorphoVaultWithdrawalModule.sol";

contract MorphoVaultTest is BaseFork {
    address constant STEAK_USDC = 0xBEEF01735c132Ada46AA9aA4c54623cAA92A64CB;
    address constant STEAK_USDT = 0xbEef047a543E45807105E51A8BBEFCc5950fcfBa;
    address constant GAUNTLET_USDC_PRIME = 0xdd0f28e19C1780eb6396170735D45153D261490d;
    address constant GAUNTLET_USDC_CORE = 0x8eB67A509616cd6A7c1B3c8C21D48FF57df3d458;

    function setUp() public {
        _baseSetUp();
        vm.label(STEAK_USDC, "steakUSDC");
        vm.label(STEAK_USDT, "steakUSDT");
        vm.label(GAUNTLET_USDC_PRIME, "gtUSDC");
        vm.label(GAUNTLET_USDC_CORE, "gtUSDCcore");
    }

    function test_FullFlow_SteakhouseUsdc() public {
        _runRoute({vault: STEAK_USDC, asset_: USDC, supplyAmount: 100_000e6, label: "Steak.USDC"});
    }

    function test_FullFlow_SteakhouseUsdt() public {
        _runRoute({vault: STEAK_USDT, asset_: USDT, supplyAmount: 100_000e6, label: "Steak.USDT"});
    }

    function test_FullFlow_GauntletUsdcPrime() public {
        _runRoute({vault: GAUNTLET_USDC_PRIME, asset_: USDC, supplyAmount: 100_000e6, label: "Gauntlet.USDC"});
    }

    function test_FullFlow_GauntletUsdcCore() public {
        _runRoute({vault: GAUNTLET_USDC_CORE, asset_: USDC, supplyAmount: 100_000e6, label: "Gauntlet.USDCcore"});
    }

    function _runRoute(address vault, address asset_, uint256 supplyAmount, string memory label) internal {
        MorphoVaultDepositModule depositMod =
            new MorphoVaultDepositModule(address(safe), vault, asset_, REBALANCER_BOT);
        MorphoVaultWithdrawalModule withdrawMod =
            new MorphoVaultWithdrawalModule(address(safe), vault, asset_, REBALANCER_BOT);

        _enableModule(address(depositMod));
        _enableModule(address(withdrawMod));

        _fundSafe(asset_, supplyAmount);

        vm.prank(REBALANCER_BOT);
        uint256 deposited = depositMod.deposit(supplyAmount);
        assertEq(deposited, supplyAmount);

        uint256 shares = IERC20Min(vault).balanceOf(address(safe));
        assertGt(shares, 0, "Safe holds MetaMorpho shares");
        console2.log(string.concat("Shares (", label, "):"), shares);

        vm.prank(REBALANCER_BOT);
        uint256 withdrawn = withdrawMod.withdrawAll();
        assertGe(withdrawn, supplyAmount - 2);
        assertEq(IERC20Min(vault).balanceOf(address(safe)), 0);
    }
}
