// SPDX-License-Identifier: MIT
pragma solidity 0.8.25;

import {console2} from "forge-std/Test.sol";

import {BaseFork, IERC20Min} from "../BaseFork.t.sol";
import {CompoundV3DepositModule} from "../../src/compound-v3/CompoundV3DepositModule.sol";
import {CompoundV3WithdrawalModule} from "../../src/compound-v3/CompoundV3WithdrawalModule.sol";
import {IComet} from "../../src/interfaces/IComet.sol";

contract CompoundV3Test is BaseFork {
    address constant C_USDC_V3 = 0xc3d688B66703497DAA19211EEdff47f25384cdc3;
    address constant C_USDT_V3 = 0x3Afdc9BCA9213A35503b077a6072F3D0d5AB0840;

    function setUp() public {
        _baseSetUp();
        vm.label(C_USDC_V3, "cUSDCv3");
        vm.label(C_USDT_V3, "cUSDTv3");
    }

    function test_FullFlow_CompoundV3Usdc() public {
        _runRoute({comet: C_USDC_V3, asset_: USDC, supplyAmount: 100_000e6, label: "Comet.USDC"});
    }

    function test_FullFlow_CompoundV3Usdt() public {
        _runRoute({comet: C_USDT_V3, asset_: USDT, supplyAmount: 100_000e6, label: "Comet.USDT"});
    }

    function _runRoute(address comet, address asset_, uint256 supplyAmount, string memory label) internal {
        CompoundV3DepositModule depositMod = new CompoundV3DepositModule(address(safe), comet, asset_, REBALANCER_BOT);
        CompoundV3WithdrawalModule withdrawMod =
            new CompoundV3WithdrawalModule(address(safe), comet, asset_, REBALANCER_BOT);

        _enableModule(address(depositMod));
        _enableModule(address(withdrawMod));

        _fundSafe(asset_, supplyAmount);

        vm.prank(REBALANCER_BOT);
        uint256 deposited = depositMod.deposit(supplyAmount);
        assertEq(deposited, supplyAmount);

        // Comet position is tracked by `Comet.balanceOf(safe)` (which returns presentValue base balance).
        uint256 cometBal = IComet(comet).balanceOf(address(safe));
        // Slight rounding from Comet's principal/index math: tolerate 1 wei.
        assertGe(cometBal, supplyAmount - 1, "Comet base balance ~= supplied");

        vm.prank(REBALANCER_BOT);
        uint256 withdrawn = withdrawMod.withdraw(type(uint256).max);

        assertGe(withdrawn, supplyAmount - 2);
        assertLe(IComet(comet).balanceOf(address(safe)), 1, "Comet base balance ~0");
        console2.log(string.concat("Safe asset after withdraw (", label, "):"), IERC20Min(asset_).balanceOf(address(safe)));
    }
}
