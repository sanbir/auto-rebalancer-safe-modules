// SPDX-License-Identifier: MIT
pragma solidity 0.8.25;

import {console2} from "forge-std/Test.sol";

import {BaseFork, IERC20Min} from "../BaseFork.t.sol";
import {Erc4626Proxy} from "../../src/proxies/Erc4626Proxy.sol";
import {FluidLendDepositModule} from "../../src/fluid/FluidLendDepositModule.sol";
import {FluidLendWithdrawalModule} from "../../src/fluid/FluidLendWithdrawalModule.sol";

contract FluidLendTest is BaseFork {
    address constant F_USDC = 0x9Fb7b4477576Fe5B32be4C1843aFB1e55F251B33;
    address constant F_USDT = 0x5C20B550819128074FD538Edf79791733ccEdd18;

    Erc4626Proxy internal proxy_;

    function setUp() public {
        _baseSetUp();
        vm.label(F_USDC, "fUSDC");
        vm.label(F_USDT, "fUSDT");
        proxy_ = new Erc4626Proxy(PROXY_ADMIN, FEE_RECIPIENT, "v1");
        vm.startPrank(PROXY_ADMIN);
        proxy_.whitelistTarget(USDC, F_USDC);
        proxy_.whitelistTarget(USDT, F_USDT);
        vm.stopPrank();
    }

    function test_FullFlow_FluidUsdc() public {
        _run(USDC, F_USDC, 100_000e6, "fUSDC");
    }

    function test_FullFlow_FluidUsdt() public {
        _run(USDT, F_USDT, 100_000e6, "fUSDT");
    }

    function _run(address asset_, address vault, uint256 supplyAmount, string memory label) internal {
        FluidLendDepositModule dep =
            new FluidLendDepositModule(address(safe), address(proxy_), vault, asset_, REBALANCER_BOT);
        FluidLendWithdrawalModule wd =
            new FluidLendWithdrawalModule(address(safe), address(proxy_), vault, asset_, REBALANCER_BOT);
        _enableModule(address(dep));
        _enableModule(address(wd));
        _fundSafe(asset_, supplyAmount);

        vm.prank(REBALANCER_BOT);
        dep.deposit(supplyAmount);
        assertGt(IERC20Min(vault).balanceOf(address(safe)), 0);

        vm.prank(REBALANCER_BOT);
        uint256 out = wd.redeemAll();
        assertGe(out, supplyAmount - 2);
        assertEq(IERC20Min(vault).balanceOf(address(safe)), 0);
        console2.log(string.concat("asset after (", label, "):"), IERC20Min(asset_).balanceOf(address(safe)));
    }
}
