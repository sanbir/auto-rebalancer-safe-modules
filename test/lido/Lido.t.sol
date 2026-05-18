// SPDX-License-Identifier: MIT
pragma solidity 0.8.25;

import {console2} from "forge-std/Test.sol";

import {BaseFork, IERC20Min} from "../BaseFork.t.sol";
import {LidoStEthDepositModule} from "../../src/lido/LidoStEthDepositModule.sol";
import {LidoStEthWithdrawalRequestModule} from "../../src/lido/LidoStEthWithdrawalRequestModule.sol";
import {IStETH, ILidoWithdrawalQueue} from "../../src/interfaces/ILido.sol";

contract LidoTest is BaseFork {
    address constant STETH = 0xae7ab96520DE3A18E5e111B5EaAb095312D7fE84;
    address constant WITHDRAWAL_QUEUE = 0x889edC2eDab5f40e902b864aD4d7AdE8E412F9B1;

    function setUp() public {
        _baseSetUp();
        vm.label(STETH, "stETH");
        vm.label(WITHDRAWAL_QUEUE, "Lido.WithdrawalQueue");
    }

    function test_FullFlow_LidoStEthDeposit() public {
        LidoStEthDepositModule depositMod = new LidoStEthDepositModule(address(safe), STETH, REBALANCER_BOT);
        _enableModule(address(depositMod));

        uint256 stakeAmount = 10 ether;
        vm.deal(address(safe), stakeAmount);
        assertEq(address(safe).balance, stakeAmount, "Safe funded with ETH");

        // Sanity: Lido must currently accept this size (it does at FORK_BLOCK; quota is large).
        assertGe(IStETH(STETH).getCurrentStakeLimit(), stakeAmount, "Lido has capacity");

        vm.prank(REBALANCER_BOT);
        uint256 minted = depositMod.deposit(stakeAmount);

        // stETH is a rebasing token; mint amount is approximately equal to ETH (1 wei rounding).
        assertGe(minted, stakeAmount - 2, "stETH minted ~= ETH staked");
        assertEq(address(safe).balance, 0, "Safe ETH consumed");
        assertGe(IERC20Min(STETH).balanceOf(address(safe)), stakeAmount - 2, "Safe holds stETH");
        console2.log("stETH balance after stake:", IERC20Min(STETH).balanceOf(address(safe)));
    }

    function test_FullFlow_LidoWithdrawalRequest() public {
        // Stake first.
        LidoStEthDepositModule depositMod = new LidoStEthDepositModule(address(safe), STETH, REBALANCER_BOT);
        _enableModule(address(depositMod));

        uint256 stakeAmount = 10 ether;
        vm.deal(address(safe), stakeAmount);
        vm.prank(REBALANCER_BOT);
        depositMod.deposit(stakeAmount);

        // Now enqueue a withdrawal request.
        LidoStEthWithdrawalRequestModule reqMod =
            new LidoStEthWithdrawalRequestModule(address(safe), WITHDRAWAL_QUEUE, STETH, REBALANCER_BOT);
        _enableModule(address(reqMod));

        uint256 stEthBefore = IERC20Min(STETH).balanceOf(address(safe));
        // Request 5 stETH back to ETH.
        uint256 requested = 5 ether;

        // Read MIN/MAX bounds and skip if our amount is out of range (defensive).
        require(requested >= ILidoWithdrawalQueue(WITHDRAWAL_QUEUE).MIN_STETH_WITHDRAWAL_AMOUNT(), "below Lido min");
        require(requested <= ILidoWithdrawalQueue(WITHDRAWAL_QUEUE).MAX_STETH_WITHDRAWAL_AMOUNT(), "above Lido max");

        vm.prank(REBALANCER_BOT);
        uint256[] memory ids = reqMod.requestWithdrawal(requested);

        assertEq(ids.length, 1, "one request id minted");
        assertGt(ids[0], 0, "request id non-zero");
        // The NFT was minted to the Safe.
        assertEq(ILidoWithdrawalQueue(WITHDRAWAL_QUEUE).balanceOf(address(safe)), 1, "Safe owns withdrawal NFT");
        assertEq(ILidoWithdrawalQueue(WITHDRAWAL_QUEUE).ownerOf(ids[0]), address(safe), "NFT owner is Safe");

        // stETH balance dropped by ~requested (rebasing rounding tolerance ±2 wei).
        uint256 stEthAfter = IERC20Min(STETH).balanceOf(address(safe));
        assertLe(stEthBefore - stEthAfter, requested + 2, "stETH ~= requested consumed");
        assertGe(stEthBefore - stEthAfter, requested - 2, "stETH ~= requested consumed (lower bound)");
        console2.log("Withdrawal request id:", ids[0]);
    }
}
