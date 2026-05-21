// SPDX-License-Identifier: MIT
pragma solidity 0.8.25;

import {console2} from "forge-std/Test.sol";

import {BaseFork, IERC20Min} from "../BaseFork.t.sol";
import {Erc4626Proxy} from "../../src/proxies/Erc4626Proxy.sol";
import {EthenaSUSDeDepositModule} from "../../src/ethena/EthenaSUSDeDepositModule.sol";
import {EthenaSUSDeCooldownModule} from "../../src/ethena/EthenaSUSDeCooldownModule.sol";
import {EthenaSUSDeUnstakeModule} from "../../src/ethena/EthenaSUSDeUnstakeModule.sol";
import {IStakedUSDe} from "../../src/interfaces/IEthena.sol";

contract EthenaTest is BaseFork {
    address constant S_USDE = 0x9D39A5DE30e57443BfF2A8307A4256c8797A3497;

    Erc4626Proxy internal proxy_;

    function setUp() public {
        _baseSetUp();
        vm.label(S_USDE, "sUSDe");
        proxy_ = new Erc4626Proxy(PROXY_ADMIN, FEE_RECIPIENT, "v1");
        vm.prank(PROXY_ADMIN);
        proxy_.whitelistTarget(USDE, S_USDE);
    }

    function test_FullFlow_EthenaSUSDe() public {
        EthenaSUSDeDepositModule dep =
            new EthenaSUSDeDepositModule(address(safe), address(proxy_), S_USDE, USDE, REBALANCER_BOT);
        EthenaSUSDeCooldownModule cool = new EthenaSUSDeCooldownModule(address(safe), S_USDE, USDE, REBALANCER_BOT);
        EthenaSUSDeUnstakeModule unstk = new EthenaSUSDeUnstakeModule(address(safe), S_USDE, USDE, REBALANCER_BOT);
        _enableModule(address(dep));
        _enableModule(address(cool));
        _enableModule(address(unstk));

        uint256 supplyAmount = 100_000e18;
        _fundSafe(USDE, supplyAmount);

        vm.prank(REBALANCER_BOT);
        dep.deposit(supplyAmount);
        uint256 shares = IERC20Min(S_USDE).balanceOf(address(safe));
        assertGt(shares, 0);
        console2.log("sUSDe shares:", shares);

        vm.prank(REBALANCER_BOT);
        cool.cooldown(type(uint256).max);
        assertEq(IERC20Min(S_USDE).balanceOf(address(safe)), 0);

        uint24 dur = IStakedUSDe(S_USDE).cooldownDuration();
        vm.warp(block.timestamp + uint256(dur) + 1);

        uint256 before_ = IERC20Min(USDE).balanceOf(address(safe));
        vm.prank(REBALANCER_BOT);
        unstk.unstake();
        uint256 afterBal = IERC20Min(USDE).balanceOf(address(safe));
        assertGe(afterBal - before_, supplyAmount - 2);
        console2.log("USDe after unstake:", afterBal);
    }
}
