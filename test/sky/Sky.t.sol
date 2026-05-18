// SPDX-License-Identifier: MIT
pragma solidity 0.8.25;

import {console2} from "forge-std/Test.sol";

import {BaseFork, IERC20Min} from "../BaseFork.t.sol";
import {SkySavingsUsdsDepositModule} from "../../src/sky/SkySavingsUsdsDepositModule.sol";
import {SkySavingsUsdsWithdrawalModule} from "../../src/sky/SkySavingsUsdsWithdrawalModule.sol";
import {SkyDsrDepositModule} from "../../src/sky/SkyDsrDepositModule.sol";
import {SkyDsrWithdrawalModule} from "../../src/sky/SkyDsrWithdrawalModule.sol";

contract SkyTest is BaseFork {
    address constant S_USDS = 0xa3931d71877C0E7a3148CB7Eb4463524FEc27fbD;
    address constant S_DAI = 0x83F20F44975D03b1b09e64809B757c47f942BEeA;

    function setUp() public {
        _baseSetUp();
        vm.label(S_USDS, "sUSDS");
        vm.label(S_DAI, "sDAI");
    }

    function test_FullFlow_SkySavingsUsds() public {
        SkySavingsUsdsDepositModule depositMod =
            new SkySavingsUsdsDepositModule(address(safe), S_USDS, USDS, REBALANCER_BOT);
        SkySavingsUsdsWithdrawalModule withdrawMod =
            new SkySavingsUsdsWithdrawalModule(address(safe), S_USDS, USDS, REBALANCER_BOT);

        _enableModule(address(depositMod));
        _enableModule(address(withdrawMod));

        uint256 supplyAmount = 100_000e18;
        _fundSafe(USDS, supplyAmount);

        vm.prank(REBALANCER_BOT);
        uint256 deposited = depositMod.deposit(supplyAmount);
        assertEq(deposited, supplyAmount);

        uint256 shares = IERC20Min(S_USDS).balanceOf(address(safe));
        assertGt(shares, 0, "Safe holds sUSDS shares");
        console2.log("sUSDS shares:", shares);

        vm.prank(REBALANCER_BOT);
        uint256 withdrawn = withdrawMod.withdrawAll();
        assertGe(withdrawn, supplyAmount - 2);
        assertEq(IERC20Min(S_USDS).balanceOf(address(safe)), 0, "all sUSDS shares burned");
    }

    function test_FullFlow_SkyDsrDai() public {
        SkyDsrDepositModule depositMod = new SkyDsrDepositModule(address(safe), S_DAI, DAI, REBALANCER_BOT);
        SkyDsrWithdrawalModule withdrawMod = new SkyDsrWithdrawalModule(address(safe), S_DAI, DAI, REBALANCER_BOT);

        _enableModule(address(depositMod));
        _enableModule(address(withdrawMod));

        uint256 supplyAmount = 100_000e18;
        _fundSafe(DAI, supplyAmount);

        vm.prank(REBALANCER_BOT);
        uint256 deposited = depositMod.deposit(supplyAmount);
        assertEq(deposited, supplyAmount);

        uint256 shares = IERC20Min(S_DAI).balanceOf(address(safe));
        assertGt(shares, 0, "Safe holds sDAI shares");

        vm.prank(REBALANCER_BOT);
        uint256 withdrawn = withdrawMod.withdrawAll();
        assertGe(withdrawn, supplyAmount - 2);
        assertEq(IERC20Min(S_DAI).balanceOf(address(safe)), 0);
        console2.log("DAI after Sky DSR withdraw:", IERC20Min(DAI).balanceOf(address(safe)));
    }
}
