// SPDX-License-Identifier: MIT
pragma solidity ^0.8.20;

import {Test, console} from "forge-std/Test.sol";
import {L2FeeCollector} from "../contracts/L2FeeCollector.sol";

contract L2FeeCollectorTest is Test {
    L2FeeCollector public collector;
    address public sequencer = address(0x5E0);
    address public user = address(0x123);

    function setUp() public {
        // This contract is self-contained; no fork RPC is needed for the PoC.
        collector = new L2FeeCollector(sequencer);
        vm.deal(user, 10_000 ether);
    }

    function test_SettleBlockRequiresSequencer() public {
        vm.prank(user);
        (bool deposited, ) = address(collector).call{value: 1 ether}("");
        assertTrue(deposited);

        vm.prank(user);
        vm.expectRevert("Not sequencer");
        collector.settleBlock();
    }

    function test_TenThousandBlockSimulationWithSpike() public {
        uint256 baselineFee = 0.01 ether;
        uint256 spikeFee = 500 ether;
        uint256 currentBlock = block.number;

        for (uint256 i = 1; i <= 10_000; i++) {
            currentBlock += 1;
            vm.roll(currentBlock);

            uint256 feeToPay = (i == 5000) ? spikeFee : baselineFee;
            vm.prank(user);
            (bool ok, ) = address(collector).call{value: feeToPay}("");
            assertTrue(ok);

            uint256 sequencerBalanceBefore = sequencer.balance;
            vm.prank(sequencer);
            collector.settleBlock();

            if (i == 5000) {
                uint256 payoutThisBlock = sequencer.balance - sequencerBalanceBefore;
                console.log("Sequencer payout at spike (ETH):", payoutThisBlock / 1e18);
                // The pool contains the spike plus its prior remainder; only 1/8 is paid.
                assertLt(payoutThisBlock, 75 ether);
                assertLt(payoutThisBlock, spikeFee);
            }
        }

        console.log("Final accumulator pool (ETH):", collector.feeAccumulatorPool() / 1e18);
        console.log("Final sequencer balance (ETH):", sequencer.balance / 1e18);
    }
}
