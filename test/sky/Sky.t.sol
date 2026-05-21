// SPDX-License-Identifier: MIT
pragma solidity 0.8.25;

import {console2} from "forge-std/Test.sol";

import {BaseFork, IERC20Min} from "../BaseFork.t.sol";
import {Erc4626Proxy} from "../../src/proxies/Erc4626Proxy.sol";
import {SkySavingsUsdsDepositModule} from "../../src/sky/SkySavingsUsdsDepositModule.sol";
import {SkySavingsUsdsWithdrawalModule} from "../../src/sky/SkySavingsUsdsWithdrawalModule.sol";
import {SkyDsrDepositModule} from "../../src/sky/SkyDsrDepositModule.sol";
import {SkyDsrWithdrawalModule} from "../../src/sky/SkyDsrWithdrawalModule.sol";

contract SkyTest is BaseFork {
    address constant S_USDS = 0xa3931d71877C0E7a3148CB7Eb4463524FEc27fbD;
    address constant S_DAI = 0x83F20F44975D03b1b09e64809B757c47f942BEeA;

    Erc4626Proxy internal proxy_;

    function setUp() public {
        _baseSetUp();
        vm.label(S_USDS, "sUSDS");
        vm.label(S_DAI, "sDAI");
        proxy_ = new Erc4626Proxy(PROXY_ADMIN, FEE_RECIPIENT, "v1");
        vm.startPrank(PROXY_ADMIN);
        proxy_.whitelistTarget(USDS, S_USDS);
        proxy_.whitelistTarget(DAI, S_DAI);
        vm.stopPrank();
    }

    function test_FullFlow_SkySavingsUsds() public {
        _run4626(USDS, S_USDS, 100_000e18, "sUSDS");
    }

    function test_FullFlow_SkyDsrDai() public {
        _run4626(DAI, S_DAI, 100_000e18, "sDAI");
    }

    function _run4626(address asset_, address vault, uint256 supplyAmount, string memory label) internal {
        // Choose module by asset (same code path).
        address dep;
        address wd;
        if (asset_ == USDS) {
            dep = address(new SkySavingsUsdsDepositModule(address(safe), address(proxy_), vault, asset_, REBALANCER_BOT));
            wd = address(
                new SkySavingsUsdsWithdrawalModule(address(safe), address(proxy_), vault, asset_, REBALANCER_BOT)
            );
        } else {
            dep = address(new SkyDsrDepositModule(address(safe), address(proxy_), vault, asset_, REBALANCER_BOT));
            wd = address(new SkyDsrWithdrawalModule(address(safe), address(proxy_), vault, asset_, REBALANCER_BOT));
        }
        _enableModule(dep);
        _enableModule(wd);
        _fundSafe(asset_, supplyAmount);

        vm.prank(REBALANCER_BOT);
        SkyDsrDepositModule(dep).deposit(supplyAmount);
        assertGt(IERC20Min(vault).balanceOf(address(safe)), 0);

        vm.prank(REBALANCER_BOT);
        uint256 out = SkyDsrWithdrawalModule(wd).redeemAll();
        assertGe(out, supplyAmount - 2);
        assertEq(IERC20Min(vault).balanceOf(address(safe)), 0);
        console2.log(string.concat("asset after (", label, "):"), IERC20Min(asset_).balanceOf(address(safe)));
    }
}
