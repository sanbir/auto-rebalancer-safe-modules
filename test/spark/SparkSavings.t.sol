// SPDX-License-Identifier: MIT
pragma solidity 0.8.25;

import {console2} from "forge-std/Test.sol";

import {BaseFork, IERC20Min} from "../BaseFork.t.sol";
import {SparkSavingsDepositModule} from "../../src/spark/SparkSavingsDepositModule.sol";
import {SparkSavingsWithdrawalModule} from "../../src/spark/SparkSavingsWithdrawalModule.sol";

contract SparkSavingsTest is BaseFork {
    address constant S_USDC = 0xBc65ad17c5C0a2A4D159fa5a503f4992c7B545FE;

    function setUp() public {
        _baseSetUp();
        vm.label(S_USDC, "sUSDC.Spark");
    }

    function test_FullFlow_SparkSavingsUsdc() public {
        SparkSavingsDepositModule depositMod =
            new SparkSavingsDepositModule(address(safe), S_USDC, USDC, REBALANCER_BOT);
        SparkSavingsWithdrawalModule withdrawMod =
            new SparkSavingsWithdrawalModule(address(safe), S_USDC, USDC, REBALANCER_BOT);

        _enableModule(address(depositMod));
        _enableModule(address(withdrawMod));

        uint256 supplyAmount = 100_000e6;
        _fundSafe(USDC, supplyAmount);

        vm.prank(REBALANCER_BOT);
        uint256 deposited = depositMod.deposit(supplyAmount);
        assertEq(deposited, supplyAmount);

        uint256 shares = IERC20Min(S_USDC).balanceOf(address(safe));
        assertGt(shares, 0, "Safe holds sUSDC shares");
        console2.log("sUSDC shares:", shares);

        vm.prank(REBALANCER_BOT);
        uint256 withdrawn = withdrawMod.withdrawAll();
        assertGe(withdrawn, supplyAmount - 2);
        assertEq(IERC20Min(S_USDC).balanceOf(address(safe)), 0);
    }
}
