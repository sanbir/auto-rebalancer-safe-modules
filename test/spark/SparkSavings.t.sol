// SPDX-License-Identifier: MIT
pragma solidity 0.8.25;

import {console2} from "forge-std/Test.sol";

import {BaseFork, IERC20Min} from "../BaseFork.t.sol";
import {Erc4626Proxy} from "../../src/proxies/Erc4626Proxy.sol";
import {SparkSavingsDepositModule} from "../../src/spark/SparkSavingsDepositModule.sol";
import {SparkSavingsWithdrawalModule} from "../../src/spark/SparkSavingsWithdrawalModule.sol";

contract SparkSavingsTest is BaseFork {
    address constant S_USDC = 0xBc65ad17c5C0a2A4D159fa5a503f4992c7B545FE;

    Erc4626Proxy internal proxy_;

    function setUp() public {
        _baseSetUp();
        vm.label(S_USDC, "Spark.sUSDC");
        proxy_ = new Erc4626Proxy(PROXY_ADMIN, FEE_RECIPIENT, "v1");
        vm.prank(PROXY_ADMIN);
        proxy_.whitelistTarget(USDC, S_USDC);
    }

    function test_FullFlow_SparkSavingsUsdc() public {
        SparkSavingsDepositModule dep =
            new SparkSavingsDepositModule(address(safe), address(proxy_), S_USDC, USDC, REBALANCER_BOT);
        SparkSavingsWithdrawalModule wd =
            new SparkSavingsWithdrawalModule(address(safe), address(proxy_), S_USDC, USDC, REBALANCER_BOT);
        _enableModule(address(dep));
        _enableModule(address(wd));
        uint256 supplyAmount = 100_000e6;
        _fundSafe(USDC, supplyAmount);

        vm.prank(REBALANCER_BOT);
        dep.deposit(supplyAmount);
        assertGt(IERC20Min(S_USDC).balanceOf(address(safe)), 0);

        vm.prank(REBALANCER_BOT);
        uint256 out = wd.redeemAll();
        assertGe(out, supplyAmount - 2);
        assertEq(IERC20Min(S_USDC).balanceOf(address(safe)), 0);
        console2.log("USDC after Spark.sUSDC:", IERC20Min(USDC).balanceOf(address(safe)));
    }
}
