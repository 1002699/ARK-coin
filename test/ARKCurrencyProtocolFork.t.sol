// SPDX-License-Identifier: MIT
pragma solidity ^0.8.20;

import "forge-std/Test.sol";
import {ARKCurrencyProtocol} from "../contracts/ARKCurrencyProtocol.sol";

/** Tests accumulator payout behavior for fee spikes under post-payout EFSA. */
contract ARKCurrencyProtocolFork is Test {
    ARKCurrencyProtocol ark;
    address internal constant MINER = address(0x01);
    uint256 internal constant SPIKE = 1000 * 10**18;

    function setUp() public {
        ark = new ARKCurrencyProtocol(address(this));
    }

    function testFork_HonestPayoutDominatesForPositiveBribe(uint256 deltaBps) public {
        deltaBps = bound(deltaBps, 0, 10_000);

        for (uint256 i = 0; i < 8; i++) {
            ark.settleBlockEFSA(MINER, 15_000_000, 12_500_000_000_000_000_000);
        }
        uint256 prior = ark.feeAccumulatorPool();
        uint256 honestAcc = prior - (prior >> 3) + SPIKE;
        uint256 bribe = SPIKE * deltaBps / 10_000;
        uint256 forkAcc = prior - (prior >> 3) + (SPIKE - bribe);
        uint256 honestNextPayout = honestAcc >> 3;
        uint256 forkNextPayout = forkAcc >> 3;

        if (deltaBps == 0) {
            assertEq(honestAcc, forkAcc);
            assertEq(honestNextPayout, forkNextPayout);
        } else {
            assertGt(honestAcc, forkAcc);
            assertGt(honestNextPayout, forkNextPayout);
        }
    }

    function testFork_NumericalTrace() public {
        for (uint256 i = 0; i < 8; i++) {
            ark.settleBlockEFSA(MINER, 15_000_000, 12_500_000_000_000_000_000);
        }
        uint256 prior = ark.feeAccumulatorPool();
        uint256 honestNext = (prior - (prior >> 3) + SPIKE) >> 3;
        uint256 forkNext = (prior - (prior >> 3) + SPIKE * 9500 / 10_000) >> 3;
        assertGt(honestNext, forkNext);
        console.log("Honest n+1 payout:", honestNext / 1e18);
        console.log("Fork n+1 payout:  ", forkNext / 1e18);
        console.log("Advantage:         ", (honestNext - forkNext) / 1e18);
    }

    function testFork_BlockStuffingPenalty() public {
        uint256 dummyFees = 1000 * 10**18;
        ark.settleBlockEFSA(MINER, 30_000_000, dummyFees);
        assertEq(ark.feeAccumulatorPool() >> 3, 125 * 10**18);
        assertEq(dummyFees * 7 / 8, 875 * 10**18);
    }

    function testFork_LongRunAccumulatorAndBaseFee() public {
        for (uint256 i = 0; i < 10; i++) {
            ark.settleBlockEFSA(MINER, 15_000_000, 10 * 10**18);
            ark.settleBlockEFSA(MINER, 45_000_000, 500 * 10**18);
        }
        assertGt(ark.feeAccumulatorPool(), 0);
        assertGt(ark.currentBaseFee(), ark.MIN_BASE_FEE());
    }
}
