// SPDX-License-Identifier: MIT
pragma solidity 0.8.25;

import {console2} from "forge-std/Test.sol";

import {BaseFork, IERC20Min} from "../BaseFork.t.sol";
import {SparklendDepositModule} from "../../src/sparklend/SparklendDepositModule.sol";
import {SparklendWithdrawalModule} from "../../src/sparklend/SparklendWithdrawalModule.sol";

contract SparklendTest is BaseFork {
    address constant SPARKLEND_POOL = 0xC13e21B648A5Ee794902342038FF3aDAB66BE987;
    // Sparklend ATokens at FORK_BLOCK
    address constant SP_USDS = 0xC02aB1A5eaA8d1B114EF786D9bde108cD4364359;
    address constant SP_USDT = 0xe7dF13b8e3d6740fe17CBE928C7334243d86c92f;

    function setUp() public {
        _baseSetUp();
        vm.label(SPARKLEND_POOL, "Sparklend.Pool");
        vm.label(SP_USDS, "spUSDS");
        vm.label(SP_USDT, "spUSDT");
    }

    function test_FullFlow_SparklendUsds() public {
        _runRoute({asset_: USDS, aToken: SP_USDS, supplyAmount: 100_000e18, label: "Spark.USDS"});
    }

    function test_FullFlow_SparklendUsdt() public {
        _runRoute({asset_: USDT, aToken: SP_USDT, supplyAmount: 100_000e6, label: "Spark.USDT"});
    }

    function _runRoute(address asset_, address aToken, uint256 supplyAmount, string memory label) internal {
        SparklendDepositModule depositMod =
            new SparklendDepositModule(address(safe), SPARKLEND_POOL, asset_, REBALANCER_BOT);
        SparklendWithdrawalModule withdrawMod =
            new SparklendWithdrawalModule(address(safe), SPARKLEND_POOL, asset_, REBALANCER_BOT);

        _enableModule(address(depositMod));
        _enableModule(address(withdrawMod));

        _fundSafe(asset_, supplyAmount);

        vm.prank(REBALANCER_BOT);
        uint256 deposited = depositMod.deposit(supplyAmount);
        assertEq(deposited, supplyAmount);
        assertGe(IERC20Min(aToken).balanceOf(address(safe)), supplyAmount - 2);

        vm.prank(REBALANCER_BOT);
        uint256 withdrawn = withdrawMod.withdrawAll();
        assertGe(withdrawn, supplyAmount - 2);
        assertLe(IERC20Min(aToken).balanceOf(address(safe)), 1);

        console2.log(string.concat("Safe asset after withdraw (", label, "):"), IERC20Min(asset_).balanceOf(address(safe)));
    }
}
