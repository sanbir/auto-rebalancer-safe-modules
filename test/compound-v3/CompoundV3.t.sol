// SPDX-License-Identifier: MIT
pragma solidity 0.8.25;

import {console2} from "forge-std/Test.sol";

import {BaseFork, IERC20Min} from "../BaseFork.t.sol";
import {CompoundV3Proxy} from "../../src/proxies/CompoundV3Proxy.sol";
import {CompoundV3DepositModule} from "../../src/compound-v3/CompoundV3DepositModule.sol";
import {CompoundV3WithdrawalModule} from "../../src/compound-v3/CompoundV3WithdrawalModule.sol";

interface IComet {
    function balanceOf(address) external view returns (uint256);
    function isAllowed(address owner, address manager) external view returns (bool);
}

contract CompoundV3Test is BaseFork {
    address constant C_USDC_V3 = 0xc3d688B66703497DAA19211EEdff47f25384cdc3;
    address constant C_USDT_V3 = 0x3Afdc9BCA9213A35503b077a6072F3D0d5AB0840;

    CompoundV3Proxy internal cProxy;

    function setUp() public {
        _baseSetUp();
        vm.label(C_USDC_V3, "cUSDCv3");
        vm.label(C_USDT_V3, "cUSDTv3");
        cProxy = new CompoundV3Proxy(PROXY_ADMIN, FEE_RECIPIENT, "v1");
        vm.startPrank(PROXY_ADMIN);
        cProxy.whitelistTarget(USDC, C_USDC_V3);
        cProxy.whitelistTarget(USDT, C_USDT_V3);
        vm.stopPrank();
    }

    function test_FullFlow_CompoundV3Usdc() public {
        _run(USDC, C_USDC_V3, 100_000e6, "cUSDCv3");
    }

    function test_FullFlow_CompoundV3Usdt() public {
        _run(USDT, C_USDT_V3, 100_000e6, "cUSDTv3");
    }

    function _run(address asset_, address comet, uint256 supplyAmount, string memory label) internal {
        CompoundV3DepositModule dep =
            new CompoundV3DepositModule(address(safe), address(cProxy), comet, asset_, REBALANCER_BOT);
        CompoundV3WithdrawalModule wd =
            new CompoundV3WithdrawalModule(address(safe), address(cProxy), comet, asset_, REBALANCER_BOT);
        _enableModule(address(dep));
        _enableModule(address(wd));

        _fundSafe(asset_, supplyAmount);

        vm.prank(REBALANCER_BOT);
        dep.deposit(supplyAmount);
        assertGe(IComet(comet).balanceOf(address(safe)), supplyAmount - 1);

        // First call to withdraw triggers Comet.allow(proxy, true).
        vm.prank(REBALANCER_BOT);
        uint256 out = wd.withdraw(type(uint256).max);
        assertGe(out, supplyAmount - 2);
        assertTrue(IComet(comet).isAllowed(address(safe), address(cProxy)), "allow set");
        assertLe(IComet(comet).balanceOf(address(safe)), 1);
        console2.log(string.concat("asset after (", label, "):"), IERC20Min(asset_).balanceOf(address(safe)));
    }
}
