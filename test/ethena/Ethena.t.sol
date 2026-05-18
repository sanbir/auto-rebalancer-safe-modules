// SPDX-License-Identifier: MIT
pragma solidity 0.8.25;

import {console2} from "forge-std/Test.sol";

import {BaseFork, IERC20Min} from "../BaseFork.t.sol";
import {EthenaSUSDeDepositModule} from "../../src/ethena/EthenaSUSDeDepositModule.sol";
import {EthenaSUSDeCooldownModule} from "../../src/ethena/EthenaSUSDeCooldownModule.sol";
import {EthenaSUSDeUnstakeModule} from "../../src/ethena/EthenaSUSDeUnstakeModule.sol";
import {IStakedUSDe} from "../../src/interfaces/IEthena.sol";

contract EthenaTest is BaseFork {
    address constant S_USDE = 0x9D39A5DE30e57443BfF2A8307A4256c8797A3497;

    function setUp() public {
        _baseSetUp();
        vm.label(S_USDE, "sUSDe");
    }

    function test_FullFlow_EthenaSUSDe() public {
        // Modules
        EthenaSUSDeDepositModule depositMod =
            new EthenaSUSDeDepositModule(address(safe), S_USDE, USDE, REBALANCER_BOT);
        EthenaSUSDeCooldownModule cooldownMod =
            new EthenaSUSDeCooldownModule(address(safe), S_USDE, USDE, REBALANCER_BOT);
        EthenaSUSDeUnstakeModule unstakeMod = new EthenaSUSDeUnstakeModule(address(safe), S_USDE, USDE, REBALANCER_BOT);

        _enableModule(address(depositMod));
        _enableModule(address(cooldownMod));
        _enableModule(address(unstakeMod));

        // ---- Deposit USDe → sUSDe ----
        uint256 supplyAmount = 100_000e18;
        _fundSafe(USDE, supplyAmount);

        vm.prank(REBALANCER_BOT);
        uint256 deposited = depositMod.deposit(supplyAmount);
        assertEq(deposited, supplyAmount);

        uint256 shares = IERC20Min(S_USDE).balanceOf(address(safe));
        assertGt(shares, 0, "Safe holds sUSDe shares");
        console2.log("sUSDe shares:", shares);

        // ---- Initiate cooldown for all shares ----
        vm.prank(REBALANCER_BOT);
        uint256 cooldownAssets = cooldownMod.cooldown(type(uint256).max);
        assertGt(cooldownAssets, 0, "cooldown queued non-zero USDe");
        assertEq(IERC20Min(S_USDE).balanceOf(address(safe)), 0, "all sUSDe shares burned into cooldown");

        // ---- Warp past cooldown ----
        uint24 cooldownDuration = IStakedUSDe(S_USDE).cooldownDuration();
        console2.log("Ethena cooldownDuration (seconds):", cooldownDuration);
        vm.warp(block.timestamp + uint256(cooldownDuration) + 1);

        // ---- Unstake → USDe back to Safe ----
        uint256 usdeBefore = IERC20Min(USDE).balanceOf(address(safe));
        vm.prank(REBALANCER_BOT);
        uint256 received = unstakeMod.unstake();
        uint256 usdeAfter = IERC20Min(USDE).balanceOf(address(safe));

        assertEq(usdeAfter - usdeBefore, received, "USDe delta matches module-reported");
        assertGe(received, supplyAmount - 2, "received ~= deposited");
        console2.log("USDe after Ethena unstake:", usdeAfter);
    }
}
