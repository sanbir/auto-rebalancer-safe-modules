// SPDX-License-Identifier: MIT
pragma solidity 0.8.25;

import {console2} from "forge-std/Test.sol";

import {BaseFork, IERC20Min} from "../BaseFork.t.sol";
import {LidoStEthWithdrawalProxy} from "../../src/proxies/LidoStEthWithdrawalProxy.sol";
import {LidoStEthDepositModule} from "../../src/lido/LidoStEthDepositModule.sol";
import {LidoStEthWithdrawalRequestModule} from "../../src/lido/LidoStEthWithdrawalRequestModule.sol";
import {IStETH, ILidoWithdrawalQueue} from "../../src/interfaces/ILido.sol";

contract LidoTest is BaseFork {
    address constant STETH = 0xae7ab96520DE3A18E5e111B5EaAb095312D7fE84;
    address constant WITHDRAWAL_QUEUE = 0x889edC2eDab5f40e902b864aD4d7AdE8E412F9B1;

    LidoStEthWithdrawalProxy internal lidoProxy;

    function setUp() public {
        _baseSetUp();
        vm.label(STETH, "stETH");
        vm.label(WITHDRAWAL_QUEUE, "Lido.WithdrawalQueue");
        lidoProxy = new LidoStEthWithdrawalProxy(PROXY_ADMIN, FEE_RECIPIENT, "v1");
        vm.prank(PROXY_ADMIN);
        lidoProxy.whitelistTarget(STETH, WITHDRAWAL_QUEUE);
    }

    function test_FullFlow_LidoStake() public {
        LidoStEthDepositModule dep = new LidoStEthDepositModule(address(safe), STETH, REBALANCER_BOT);
        _enableModule(address(dep));

        uint256 stake = 10 ether;
        vm.deal(address(safe), stake);
        assertGe(IStETH(STETH).getCurrentStakeLimit(), stake);

        vm.prank(REBALANCER_BOT);
        uint256 minted = dep.deposit(stake);
        assertGe(minted, stake - 2);
        assertEq(address(safe).balance, 0);
        assertGe(IERC20Min(STETH).balanceOf(address(safe)), stake - 2);
        console2.log("stETH after stake:", IERC20Min(STETH).balanceOf(address(safe)));
    }

    function test_FullFlow_LidoWithdrawalRequest_viaProxy() public {
        // Stake first
        LidoStEthDepositModule dep = new LidoStEthDepositModule(address(safe), STETH, REBALANCER_BOT);
        _enableModule(address(dep));
        vm.deal(address(safe), 10 ether);
        vm.prank(REBALANCER_BOT);
        dep.deposit(10 ether);

        // Request via proxy
        LidoStEthWithdrawalRequestModule req = new LidoStEthWithdrawalRequestModule(
            address(safe), address(lidoProxy), WITHDRAWAL_QUEUE, STETH, REBALANCER_BOT
        );
        _enableModule(address(req));

        uint256 stEthBefore = IERC20Min(STETH).balanceOf(address(safe));
        uint256 requested = 5 ether;
        require(requested >= ILidoWithdrawalQueue(WITHDRAWAL_QUEUE).MIN_STETH_WITHDRAWAL_AMOUNT(), "below min");
        require(requested <= ILidoWithdrawalQueue(WITHDRAWAL_QUEUE).MAX_STETH_WITHDRAWAL_AMOUNT(), "above max");

        vm.prank(REBALANCER_BOT);
        req.requestWithdrawal(requested);

        assertEq(ILidoWithdrawalQueue(WITHDRAWAL_QUEUE).balanceOf(address(safe)), 1);
        uint256 stEthAfter = IERC20Min(STETH).balanceOf(address(safe));
        // stETH consumed approximately equals requested.
        assertLe(stEthBefore - stEthAfter, requested + 2);
        assertGe(stEthBefore - stEthAfter, requested - 2);
        console2.log("withdrawal NFT count:", ILidoWithdrawalQueue(WITHDRAWAL_QUEUE).balanceOf(address(safe)));
    }
}
