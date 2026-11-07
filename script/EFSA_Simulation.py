#!/usr/bin/env python3
"""Compare simplified Bitcoin first-price, EIP-1559, and ARK EFSA fee rewards."""

from dataclasses import dataclass, field
from typing import List

import matplotlib.pyplot as plt
import numpy as np


@dataclass
class SimParams:
    n_blocks: int = 1000
    weight_target: int = 30_000_000
    weight_max: int = 60_000_000
    initial_base_fee: float = 1.0
    min_base_fee: float = 0.1
    gamma: float = 1 / 8
    initial_subsidy: float = 50.0
    halving_interval: int = 210_000
    min_security_floor: float = 1.0
    spike_blocks: List[int] = field(default_factory=lambda: [100, 300, 500, 700, 900])
    spike_magnitude: float = 1000.0
    normal_fee_rate: float = 5.0


def simulate(params: SimParams):
    n = params.n_blocks
    rng = np.random.default_rng(42)
    bitcoin = np.zeros(n)
    eip_miner = np.zeros(n)
    eip_burn = np.zeros(n)
    ark_miner = np.zeros(n)
    ark_acc = np.zeros(n)
    base_fee = params.initial_base_fee
    accumulator = 0.0

    for i in range(n):
        spike = i in params.spike_blocks
        fees = params.spike_magnitude if spike else params.normal_fee_rate * rng.exponential()
        subsidy = params.initial_subsidy / 2 ** min(i // params.halving_interval, 64)
        bitcoin[i] = subsidy + fees

        weight = params.weight_max if spike else int(params.weight_target * 0.6)
        base_fees = base_fee * weight / params.weight_target
        eip_burn[i] = base_fees
        eip_miner[i] = params.normal_fee_rate * (0.5 if spike else 0.1)

        payout = params.gamma * accumulator
        accumulator = (1 - params.gamma) * accumulator + base_fees
        effective_subsidy = max(subsidy, params.min_security_floor - payout, 0)
        ark_miner[i] = effective_subsidy + payout + params.normal_fee_rate * (0.5 if spike else 0.1)
        ark_acc[i] = accumulator

        delta = (weight - params.weight_target) / params.weight_target
        base_fee = max(params.min_base_fee, base_fee * (1 + delta / 8))

    return bitcoin, eip_miner, eip_burn, ark_miner, ark_acc


def main():
    params = SimParams()
    bitcoin, eip_miner, eip_burn, ark_miner, ark_acc = simulate(params)
    print(f"Average miner revenue: Bitcoin={bitcoin.mean():.2f}, EIP-1559={eip_miner.mean():.2f}, ARK={ark_miner.mean():.2f}")
    print(f"Total EIP-1559 base-fee burn: {eip_burn.sum():.2f}")
    print(f"Final ARK accumulator: {ark_acc[-1]:.2f}")

    fig, axes = plt.subplots(2, 1, figsize=(14, 9), sharex=True)
    axes[0].plot(bitcoin, label="Bitcoin first-price", alpha=0.7)
    axes[0].plot(eip_miner, label="EIP-1559 miner tips", alpha=0.7)
    axes[0].plot(ark_miner, label="ARK EFSA", alpha=0.8)
    for block in params.spike_blocks:
        axes[0].axvline(block, color="red", alpha=0.25, linestyle="--")
    axes[0].set_ylabel("Miner revenue")
    axes[0].legend()
    axes[0].grid(alpha=0.3)

    axes[1].plot(ark_acc, label="ARK accumulator")
    axes[1].plot(eip_burn, label="EIP-1559 base fee burned", alpha=0.6)
    axes[1].set_xlabel("Block height")
    axes[1].set_ylabel("Abstract units")
    axes[1].legend()
    axes[1].grid(alpha=0.3)
    plt.tight_layout()
    plt.savefig("efsa_simulation.png", dpi=150, bbox_inches="tight")
    print("Plot saved to efsa_simulation.png")


if __name__ == "__main__":
    main()
