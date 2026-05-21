// SPDX-License-Identifier: MIT
pragma solidity 0.8.25;

import {console2} from "forge-std/Test.sol";

import {BaseFork, IERC20Min} from "../BaseFork.t.sol";
import {AaveV3Proxy} from "../../src/proxies/AaveV3Proxy.sol";
import {SparklendDepositModule} from "../../src/sparklend/SparklendDepositModule.sol";
import {SparklendWithdrawalModule} from "../../src/sparklend/SparklendWithdrawalModule.sol";

contract SparklendTest is BaseFork {
    address constant SPARKLEND_POOL = 0xC13e21B648A5Ee794902342038FF3aDAB66BE987;
    address constant SP_USDS = 0xC02aB1A5eaA8d1B114EF786D9bde108cD4364359;
    address constant SP_USDT = 0xe7dF13b8e3d6740fe17CBE928C7334243d86c92f;

    AaveV3Proxy internal sparkProxy;

    function setUp() public {
        _baseSetUp();
        vm.label(SPARKLEND_POOL, "Sparklend.Pool");
        vm.label(SP_USDS, "spUSDS");
        vm.label(SP_USDT, "spUSDT");

        sparkProxy = new AaveV3Proxy(PROXY_ADMIN, FEE_RECIPIENT, "v1");
        vm.startPrank(PROXY_ADMIN);
        sparkProxy.whitelistTarget(USDS, SPARKLEND_POOL);
        sparkProxy.whitelistTarget(USDT, SPARKLEND_POOL);
        vm.stopPrank();
    }

    function test_FullFlow_SparklendUsds() public {
        _run(USDS, SP_USDS, 100_000e18, "Spark.USDS");
    }

    function test_FullFlow_SparklendUsdt() public {
        _run(USDT, SP_USDT, 100_000e6, "Spark.USDT");
    }

    function _run(address asset_, address aToken, uint256 supplyAmount, string memory label) internal {
        SparklendDepositModule dep =
            new SparklendDepositModule(address(safe), address(sparkProxy), SPARKLEND_POOL, asset_, REBALANCER_BOT);
        SparklendWithdrawalModule wd =
            new SparklendWithdrawalModule(address(safe), address(sparkProxy), SPARKLEND_POOL, asset_, REBALANCER_BOT);
        _enableModule(address(dep));
        _enableModule(address(wd));
        _fundSafe(asset_, supplyAmount);

        vm.prank(REBALANCER_BOT);
        dep.deposit(supplyAmount);
        assertGe(IERC20Min(aToken).balanceOf(address(safe)), supplyAmount - 2);

        vm.prank(REBALANCER_BOT);
        uint256 wOut = wd.withdrawAll();
        assertGe(wOut, supplyAmount - 2);
        assertLe(IERC20Min(aToken).balanceOf(address(safe)), 1);
        console2.log(string.concat("asset after (", label, "):"), IERC20Min(asset_).balanceOf(address(safe)));
    }
}
