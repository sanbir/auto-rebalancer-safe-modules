// SPDX-License-Identifier: MIT
pragma solidity 0.8.25;

import {console2} from "forge-std/Test.sol";

import {BaseFork, IERC20Min} from "../BaseFork.t.sol";
import {FluidLendDepositModule} from "../../src/fluid/FluidLendDepositModule.sol";
import {FluidLendWithdrawalModule} from "../../src/fluid/FluidLendWithdrawalModule.sol";

contract FluidLendTest is BaseFork {
    address constant F_USDC = 0x9Fb7b4477576Fe5B32be4C1843aFB1e55F251B33;
    address constant F_USDT = 0x5C20B550819128074FD538Edf79791733ccEdd18;

    function setUp() public {
        _baseSetUp();
        vm.label(F_USDC, "fUSDC");
        vm.label(F_USDT, "fUSDT");
    }

    function test_FullFlow_FluidLendUsdc() public {
        _runRoute({fToken: F_USDC, asset_: USDC, supplyAmount: 100_000e6, label: "Fluid.USDC"});
    }

    function test_FullFlow_FluidLendUsdt() public {
        _runRoute({fToken: F_USDT, asset_: USDT, supplyAmount: 100_000e6, label: "Fluid.USDT"});
    }

    function _runRoute(address fToken, address asset_, uint256 supplyAmount, string memory label) internal {
        FluidLendDepositModule depositMod = new FluidLendDepositModule(address(safe), fToken, asset_, REBALANCER_BOT);
        FluidLendWithdrawalModule withdrawMod =
            new FluidLendWithdrawalModule(address(safe), fToken, asset_, REBALANCER_BOT);
        _enableModule(address(depositMod));
        _enableModule(address(withdrawMod));

        _fundSafe(asset_, supplyAmount);

        vm.prank(REBALANCER_BOT);
        uint256 deposited = depositMod.deposit(supplyAmount);
        assertEq(deposited, supplyAmount);

        uint256 shares = IERC20Min(fToken).balanceOf(address(safe));
        assertGt(shares, 0, "Safe holds f-shares");
        console2.log(string.concat("Fluid shares (", label, "):"), shares);

        vm.prank(REBALANCER_BOT);
        uint256 withdrawn = withdrawMod.withdrawAll();
        assertGe(withdrawn, supplyAmount - 2);
        assertEq(IERC20Min(fToken).balanceOf(address(safe)), 0);
    }
}
