// SPDX-License-Identifier: MIT
pragma solidity ^0.8.20;

/**
 * @title L2FeeCollector
 * @notice PoC fee accumulator for native ETH fees on an L2.
 * @dev    This is a fixed-fraction leaky-bucket model, not an EMA of a fee
 *         observation. Deposits are added immediately; settleBlock pays 1/8
 *         of the current pool, including deposits received before settlement.
 */
contract L2FeeCollector {
    uint256 public feeAccumulatorPool;
    uint256 public constant DECAY_DENOMINATOR = 8;
    address public immutable sequencer;
    bool private _settling;

    event FeesDeposited(uint256 amount);
    event PayoutProcessed(uint256 payout, uint256 remainingPool);

    constructor(address _sequencer) {
        require(_sequencer != address(0), "Invalid sequencer");
        sequencer = _sequencer;
    }

    modifier onlySequencer() {
        require(msg.sender == sequencer, "Not sequencer");
        _;
    }

    modifier nonReentrant() {
        require(!_settling, "Reentrant call");
        _settling = true;
        _;
        _settling = false;
    }

    // L2 users or fee-routing middleware deposit native ETH here.
    // This is intentionally open; deposits may affect the next settlement.
    receive() external payable {
        feeAccumulatorPool += msg.value;
        emit FeesDeposited(msg.value);
    }

    // Triggered once per modeled block by the sequencer.
    function settleBlock() external onlySequencer nonReentrant {
        uint256 payout = feeAccumulatorPool / DECAY_DENOMINATOR;
        feeAccumulatorPool -= payout;

        if (payout > 0) {
            (bool success, ) = payable(sequencer).call{value: payout}("");
            require(success, "ETH transfer failed");
        }

        emit PayoutProcessed(payout, feeAccumulatorPool);
    }
}
