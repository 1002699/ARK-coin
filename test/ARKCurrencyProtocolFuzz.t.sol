// SPDX-License-Identifier: MIT
pragma solidity ^0.8.20;

import "forge-std/Test.sol";
import {ARKCurrencyProtocol} from "../contracts/ARKCurrencyProtocol.sol";

contract ARKCurrencyProtocolFuzz is Test {
    ARKCurrencyProtocol ark;
    address internal constant MINER = address(0xBEEF);

    function setUp() public {
        ark = new ARKCurrencyProtocol(address(this));
    }

    function testFuzz_AccumulatorNonNegative(uint256 weightUsed, uint256 baseFees) public {
        weightUsed = bound(weightUsed, 0, ark.WEIGHT_MAX());
        baseFees = bound(baseFees, 0, 1_000_000 * 10**18);
        ark.settleBlockEFSA(MINER, weightUsed, baseFees);
        assertGe(ark.feeAccumulatorPool(), 0);
    }

    function testFuzz_EFSAConservation(uint256 weightUsed, uint256 baseFees) public {
        weightUsed = bound(weightUsed, 0, ark.WEIGHT_MAX());
        baseFees = bound(baseFees, 0, 1_000_000 * 10**18);
        uint256 priorAcc = ark.feeAccumulatorPool();
        ark.settleBlockEFSA(MINER, weightUsed, baseFees);
        uint256 expectedPayout = priorAcc >> 3;
        assertEq(ark.feeAccumulatorPool(), priorAcc - expectedPayout + baseFees);
    }

    function testFuzz_BaseFeeLowerBound(uint256 weightUsed) public {
        weightUsed = bound(weightUsed, 0, ark.WEIGHT_MAX());
        for (uint256 i = 0; i < 50; i++) {
            ark.settleBlockEFSA(MINER, weightUsed, 0);
            assertGe(ark.currentBaseFee(), ark.MIN_BASE_FEE());
        }
    }

    function testFuzz_BaseFeeMaxGrowth(uint256 weightUsed) public {
        weightUsed = bound(weightUsed, ark.WEIGHT_TARGET(), ark.WEIGHT_MAX());
        for (uint256 i = 0; i < 20; i++) {
            uint256 beforeFee = ark.currentBaseFee();
            ark.settleBlockEFSA(MINER, weightUsed, 0);
            assertLe(ark.currentBaseFee(), beforeFee + beforeFee / 8);
        }
    }

    function testFuzz_HalvingSupplyCap() public {
        for (uint256 i = 0; i < 1000; i++) {
            ark.settleBlockEFSA(MINER, 15_000_000, 0);
            uint256 maxPossible = ark.MAX_BASE_SUPPLY() + ark.MIN_SECURITY_FLOOR() * 1000;
            assertLe(ark.totalSupply(), maxPossible);
        }
    }

    function testFuzz_SubsidyHalving(uint256 era) public view {
        era = bound(era, 0, 5);
        uint256 height = era * ark.HALVING_INTERVAL();
        uint256 expectedSubsidy = ark.INITIAL_SUBSIDY() >> era;
        assertEq(ark.getBlockSubsidy(height, 0), expectedSubsidy);
    }

    function testFuzz_CommitRevealDelay(uint256 blocksAdvanced) public {
        blocksAdvanced = bound(blocksAdvanced, 0, 5);
        uint256 amount = 10 * 10**18;
        bytes32 salt = bytes32(uint256(42));
        address recipient = address(0xCAFE);
        bytes32 commitHash = keccak256(abi.encodePacked(address(this), recipient, amount, salt));
        ark.commitPQTransfer(commitHash);

        for (uint256 i = 0; i < blocksAdvanced; i++) {
            ark.settleBlockEFSA(MINER, 15_000_000, 0);
        }

        vm.expectRevert("ARK: Confirmation window not yet met (z < 6)");
        ark.executePQTransfer(recipient, amount, salt);
    }

    function testFuzz_CancelAndRecommit(uint256 amount1, uint256 amount2) public {
        amount1 = bound(amount1, 1, 100 * 10**18);
        amount2 = bound(amount2, 1, 100 * 10**18);
        address recipient = address(0xCAFE);
        bytes32 salt1 = bytes32(uint256(1));
        bytes32 salt2 = bytes32(uint256(2));
        bytes32 hash1 = keccak256(abi.encodePacked(address(this), recipient, amount1, salt1));
        ark.commitPQTransfer(hash1);
        ark.cancelPQTransfer();

        bytes32 hash2 = keccak256(abi.encodePacked(address(this), recipient, amount2, salt2));
        ark.commitPQTransfer(hash2);
        (bytes32 storedHash,,) = ark.pqCommitments(address(this));
        assertEq(storedHash, hash2);
    }
}
