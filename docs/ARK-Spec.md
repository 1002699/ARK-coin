# ARK: Peer-to-Peer Electronic Cash and Settlement Architecture

**Version:** 1.0  
**Date:** November 2026  
**Status:** Design specification; not deployed

> This document describes a proposed architecture, not implemented or independently verified protocol capabilities. The Solidity contract in this repository is a reference model and does not implement the complete consensus, channel, zero-knowledge, or post-quantum systems described here.

## Abstract

ARK proposes combining proof-of-work Sybil resistance with an Elastic Fee-Smoothing Accumulator (EFSA). It also describes potential payment-channel and post-quantum script-layer mechanisms. Those components require separate protocol designs, cryptographic specifications, and security review; they are not supplied by the token contract alone.

## I. Design goals

| Concern | Proposed direction |
|---|---|
| Fee-spike incentives | Post-payout fee smoothing through EFSA |
| Fee market | Elastic block weight and a base-fee adjustment rule |
| Payment-channel jamming | Hold fees and path-validation mechanisms |
| Quantum-vulnerable signatures | Migration to standardized post-quantum signature schemes |

## II. Consensus model (proposal)

- Sybil resistance: proof of work; the proposed hash function and ASIC-resistance claims require analysis.
- Finality: probabilistic, based on the underlying chain's consensus assumptions.
- Target block interval: 10 minutes.
- Weight target: 30,000,000 WU; maximum: 60,000,000 WU.

## III. Fee market

### Base-fee update

The reference implementation updates the base fee by at most approximately one eighth of the current fee per block, based on weight relative to target, and applies a configured minimum.

### Post-payout accumulator

For accumulator state \(A_{n-1}\), base fees \(F_n\), and \(\gamma=1/8\):

\[
P_n = \gamma A_{n-1}, \qquad A_n=(1-\gamma)A_{n-1}+F_n.
\]

The reference contract implements integer arithmetic using a right shift for the payout. Its `baseFeesCollected` argument is trusted sequencer input, not independently verified fee collection. The contract does not establish a formal game-theoretic theorem; claims about incentives depend on the complete chain, transaction, bribe, and miner models.

### Block reward

The reference model mints a halving subsidy plus the prior accumulator payout. Its conditional security floor can result in issuance beyond `MAX_BASE_SUPPLY`; that constant caps the halving subsidy, not total supply.

## IV. Monetary policy

- Initial subsidy: 50 ARK.
- Halving interval: 210,000 modeled blocks.
- Nominal halving subsidy is shifted by the number of completed eras.
- A conditional reward floor is included in the reference implementation and should be calibrated and evaluated separately before deployment.

## V. Payment channels and post-quantum security (research directions)

The proposed forward-indexed PTLCs, anti-jamming mechanisms, threshold DLCs, lattice signatures, and ZK-STARK aggregation are not implemented in this repository. Any concrete design must define its threat model, wire formats, key lifecycle, parameter sets, implementation constraints, and independent cryptographic review. Commit-reveal by itself does not provide post-quantum signatures or protect funds from a compromised signing key.

## VI. Reference implementation and tests

- `contracts/ARKCurrencyProtocol.sol`: Solidity economic reference model.
- `test/`: unit, fuzz, and fee-spike scenario tests.
- `script/EFSA_Simulation.py`: simplified illustrative simulation; its assumptions are not a security or economic proof.
- `scripts/Deploy.s.sol`: Foundry deployment script.

Run Solidity tests with `forge test`. Run the simulation with `pip install numpy matplotlib` followed by `python script/EFSA_Simulation.py`.

## References

1. Nakamoto, S. (2008). *Bitcoin: A Peer-to-Peer Electronic Cash System.*
2. Carlsten, M., Kalodner, H., Weinberg, S.M., and Narayanan, A. (2016). *On the Instability of Bitcoin Without the Block Reward.* CCS '16.
3. Eyal, I. and Sirer, E.G. (2014). *Majority is Not Enough: Bitcoin Mining is Vulnerable.* FC '14.
4. Roughgarden, T. (2021). *Transaction Fee Mechanism Design for the Ethereum Blockchain.* EC '21.
5. NIST FIPS 204 (2024). *Module-Lattice-Based Digital Signature Standard (ML-DSA).*
6. RFC 9591 (2024). *The Flexible Round-Optimized Schnorr Threshold (FROST) Protocol for Two-Round Schnorr Signatures.*
