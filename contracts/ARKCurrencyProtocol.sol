// SPDX-License-Identifier: MIT
pragma solidity ^0.8.20;

import "@openzeppelin/contracts/token/ERC20/ERC20.sol";
import "@openzeppelin/contracts/access/Ownable.sol";
import "@openzeppelin/contracts/utils/Pausable.sol";

/**
 * @title ARKCurrencyProtocol
 * @notice Reference model for ARK token economics. This is an L2 bridge /
 *         sequencer state machine, NOT a standalone L1. In production, a
 *         permissionless PoW L1 mirrors this economic state.
 * @dev    settleBlockEFSA is onlyOwner (sequencer) — the sequencer is the
 *         trusted party in this context, analogous to a rollup operator.
 *         In particular, baseFeesCollected is trusted sequencer input and is
 *         not independently verified by this reference contract.
 * @notice Implements:
 *  1. Halving Block Subsidy + Conditional Tail-Security Floor (Carlsten Mitigation)
 *  2. Elastic Fee-Smoothing Accumulator (EFSA) with 1/8th EMA decay (Post-Payout)
 *  3. Commit-Reveal Transfer Shield (not a substitute for post-quantum signatures)
 */
contract ARKCurrencyProtocol is ERC20, Ownable, Pausable {
    // --- Monetary Constants ---
    uint256 public constant INITIAL_MINT = 500_000 * 10**18;
    uint256 public constant MAX_BASE_SUPPLY = 1_000_000 * 10**18;
    uint256 public constant INITIAL_SUBSIDY = 50 * 10**18;
    uint256 public constant HALVING_INTERVAL = 210_000;
    uint256 public constant MIN_SECURITY_FLOOR = 1 * 10**18; // Conditional tail floor

    // --- EIP-1559 / Fusaka-Scale Elastic Weight Constants ---
    uint256 public constant WEIGHT_TARGET = 30_000_000;
    uint256 public constant WEIGHT_MAX = 60_000_000;
    uint256 public constant MIN_BASE_FEE = 100_000_000; // 0.1 Gwei floor

    // --- Consensus & EFSA State Variables ---
    uint256 public currentBlockHeight;
    uint256 public currentBaseFee;
    uint256 public feeAccumulatorPool; // A_n: Rolling smoothed fee pool

    // --- Commit-Reveal Transfer Shield State ---
    struct SpendCommitment {
        bytes32 commitHash;
        uint256 commitBlock;
        bool executed;
    }
    mapping(address => SpendCommitment) public pqCommitments;
    uint256 public constant PQ_CONFIRMATION_DELAY = 6;

    event BlockSettled(
        uint256 indexed height,
        address indexed miner,
        uint256 subsidyPaid,
        uint256 smoothedFeePaid,
        uint256 newBaseFee,
        uint256 remainingAccumulator
    );
    event PQTransferCommitted(address indexed sender, bytes32 commitHash, uint256 blockHeight);
    event PQTransferExecuted(address indexed sender, address indexed recipient, uint256 amount);
    event PQTransferCancelled(address indexed sender, bytes32 commitHash);

    constructor(address initialOwner)
        ERC20("ARK", "ARK")
        Ownable(initialOwner)
    {
        _mint(msg.sender, INITIAL_MINT);
        currentBaseFee = 1_000_000_000; // 1 Gwei initial base fee
    }

    /**
     * @notice Computes the Halving Subsidy + Conditional Tail Floor.
     * @dev    MIN_SECURITY_FLOOR can cause issuance beyond MAX_BASE_SUPPLY;
     *         MAX_BASE_SUPPLY caps the halving subsidy, not all token issuance.
     */
    function getBlockSubsidy(uint256 height, uint256 smoothedFeePayout) public view returns (uint256) {
        uint256 halvings = height / HALVING_INTERVAL;
        uint256 baseSubsidy = 0;

        if (halvings < 64 && totalSupply() < MAX_BASE_SUPPLY) {
            baseSubsidy = INITIAL_SUBSIDY >> halvings;
            if (totalSupply() + baseSubsidy > MAX_BASE_SUPPLY) {
                baseSubsidy = MAX_BASE_SUPPLY - totalSupply();
            }
        }

        // Carlsten et al. (2016) Mitigation: Ensure total reward >= MIN_SECURITY_FLOOR
        if (baseSubsidy + smoothedFeePayout < MIN_SECURITY_FLOOR) {
            return MIN_SECURITY_FLOOR - smoothedFeePayout;
        }
        return baseSubsidy;
    }

    /**
     * @notice Settles a block using the Elastic Fee-Smoothing Accumulator (EFSA)
     * @dev    Post-Payout (Delayed-Inflow) ordering:
     *         P_n = gamma * A_{n-1}
     *         A_n = (1 - gamma) * A_{n-1} + F_{base, n}
     *         baseFeesCollected is trusted input from the sequencer; this
     *         reference contract cannot verify external fee collection.
     * @param miner Address of the block producer
     * @param weightUsed Total block weight used (up to 60M WU)
     * @param baseFeesCollected Total base fees paid by users in this block
     */
    function settleBlockEFSA(
        address miner,
        uint256 weightUsed,
        uint256 baseFeesCollected
    ) external onlyOwner whenNotPaused {
        require(miner != address(0), "ARK: Invalid miner");
        require(weightUsed <= WEIGHT_MAX, "ARK: Exceeds 60M max block weight");

        // 1. Payout from PRIOR accumulator state: P_n = gamma * A_{n-1}
        uint256 smoothedFeePayout = feeAccumulatorPool >> 3; // gamma = 1/8

        // 2. Update accumulator: A_n = (1 - gamma) * A_{n-1} + F_{base, n}
        feeAccumulatorPool = (feeAccumulatorPool - smoothedFeePayout) + baseFeesCollected;

        // 3. Calculate block subsidy (with conditional security floor)
        uint256 subsidy = getBlockSubsidy(currentBlockHeight, smoothedFeePayout);

        // 4. Update Base Fee using EIP-1559 / Fusaka 30M target formula
        if (weightUsed > WEIGHT_TARGET) {
            uint256 weightDelta = weightUsed - WEIGHT_TARGET;
            uint256 feeDelta = (currentBaseFee * weightDelta) / WEIGHT_TARGET / 8;
            currentBaseFee += (feeDelta > 0 ? feeDelta : 1);
        } else if (weightUsed < WEIGHT_TARGET) {
            uint256 weightDelta = WEIGHT_TARGET - weightUsed;
            uint256 feeDelta = (currentBaseFee * weightDelta) / WEIGHT_TARGET / 8;
            if (currentBaseFee - feeDelta >= MIN_BASE_FEE) {
                currentBaseFee -= feeDelta;
            } else {
                currentBaseFee = MIN_BASE_FEE;
            }
        }

        currentBlockHeight += 1;

        // 5. Mint subsidy and disburse smoothed fees to miner
        if (subsidy + smoothedFeePayout > 0) {
            _mint(miner, subsidy + smoothedFeePayout);
        }

        emit BlockSettled(
            currentBlockHeight - 1,
            miner,
            subsidy,
            smoothedFeePayout,
            currentBaseFee,
            feeAccumulatorPool
        );
    }

    /**
     * @notice Step 1 of the commit-reveal transfer flow. Commit before reveal.
     * @dev    Prevents silent overwrite of an active (unexecuted) commitment.
     */
    function commitPQTransfer(bytes32 _commitHash) external whenNotPaused {
        require(_commitHash != bytes32(0), "ARK: Invalid commitment");
        SpendCommitment storage comm = pqCommitments[msg.sender];
        require(
            comm.commitHash == bytes32(0) || comm.executed,
            "ARK: Active commitment exists; cancel first"
        );

        comm.commitHash = _commitHash;
        comm.commitBlock = currentBlockHeight;
        comm.executed = false;

        emit PQTransferCommitted(msg.sender, _commitHash, currentBlockHeight);
    }

    /**
     * @notice Cancels an active (unexecuted) commitment.
     */
    function cancelPQTransfer() external whenNotPaused {
        SpendCommitment storage comm = pqCommitments[msg.sender];
        require(comm.commitHash != bytes32(0), "ARK: No active commitment");
        require(!comm.executed, "ARK: Already executed");

        bytes32 oldHash = comm.commitHash;
        comm.commitHash = bytes32(0);
        comm.commitBlock = 0;
        comm.executed = false;

        emit PQTransferCancelled(msg.sender, oldHash);
    }

    /**
     * @notice Step 2 of the commit-reveal transfer flow: reveal and execute after 6 blocks.
     * @dev    This protects the recipient and amount from being changed after
     *         commitment, but does not make the transaction or signatures
     *         post-quantum secure.
     */
    function executePQTransfer(
        address recipient,
        uint256 amount,
        bytes32 salt
    ) external whenNotPaused {
        require(recipient != address(0), "ARK: Invalid recipient");
        require(amount > 0, "ARK: Amount must be positive");

        SpendCommitment storage comm = pqCommitments[msg.sender];
        require(comm.commitHash != bytes32(0), "ARK: No active commitment");
        require(!comm.executed, "ARK: Commitment already executed");
        require(
            currentBlockHeight >= comm.commitBlock + PQ_CONFIRMATION_DELAY,
            "ARK: Confirmation window not yet met (z < 6)"
        );

        bytes32 expectedHash = keccak256(abi.encodePacked(msg.sender, recipient, amount, salt));
        require(expectedHash == comm.commitHash, "ARK: Invalid reveal preimage");

        // Mark and clear before transferring; a revert rolls back both changes.
        comm.executed = true;
        comm.commitHash = bytes32(0);
        comm.commitBlock = 0;
        _transfer(msg.sender, recipient, amount);

        emit PQTransferExecuted(msg.sender, recipient, amount);
    }

    function pause() external onlyOwner {
        _pause();
    }

    function unpause() external onlyOwner {
        _unpause();
    }

    function _update(address from, address to, uint256 value)
        internal
        override
        whenNotPaused
    {
        super._update(from, to, value);
    }
}
