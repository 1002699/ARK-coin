// SPDX-License-Identifier: MIT
pragma solidity ^0.8.20;

import "forge-std/Test.sol";
import {ARKCurrencyProtocol} from "../contracts/ARKCurrencyProtocol.sol";

contract ARKCurrencyProtocolTest is Test {
    ARKCurrencyProtocol ark;

    address internal constant MINER = address(0xBEEF);
    address internal constant RECIPIENT = address(0xCAFE);

    function setUp() public {
        ark = new ARKCurrencyProtocol(address(this));
    }

    function testInitialSupplyAndOwnership() public {
        assertEq(ark.name(), "ARK");
        assertEq(ark.symbol(), "ARK");
        assertEq(ark.totalSupply(), ark.INITIAL_MINT());
        assertEq(ark.owner(), address(this));
        assertEq(ark.currentBaseFee(), 1_000_000_000);
        assertEq(ark.currentBlockHeight(), 0);
    }

    function testSettleBlockEFSA_mintsSubsidyAndAdvancesHeight() public {
        uint256 beforeSupply = ark.totalSupply();

        ark.settleBlockEFSA(MINER, 15_000_000, 0);

        assertEq(ark.currentBlockHeight(), 1);
        assertEq(ark.balanceOf(MINER), 50 * 10**18);
        assertGt(ark.totalSupply(), beforeSupply);
        assertGt(ark.currentBaseFee(), 0);
    }

    function testCommitRevealTransfer_happyPath() public {
        uint256 amount = 10 * 10**18;
        uint256 salt = 123456;
        bytes32 commitHash = keccak256(abi.encodePacked(address(this), RECIPIENT, amount, salt));

        ark.commitPQTransfer(commitHash);

        // Advance enough blocks so the confirmation window is met.
        for (uint256 i = 0; i < 7; i++) {
            ark.settleBlockEFSA(MINER, 15_000_000, 0);
        }

        uint256 senderBalanceBefore = ark.balanceOf(address(this));
        uint256 recipientBalanceBefore = ark.balanceOf(RECIPIENT);

        ark.executePQTransfer(RECIPIENT, amount, bytes32(salt));

        assertEq(ark.balanceOf(RECIPIENT), recipientBalanceBefore + amount);
        assertEq(ark.balanceOf(address(this)), senderBalanceBefore - amount);
    }

    function testExecutePQTransfer_revertsOnInvalidRecipient() public {
        uint256 amount = 10 * 10**18;
        uint256 salt = 123456;
        bytes32 commitHash = keccak256(abi.encodePacked(address(this), RECIPIENT, amount, salt));

        ark.commitPQTransfer(commitHash);

        for (uint256 i = 0; i < 7; i++) {
            ark.settleBlockEFSA(MINER, 15_000_000, 0);
        }

        vm.expectRevert("ARK: Invalid recipient");
        ark.executePQTransfer(address(0), amount, bytes32(salt));
    }

    function testExecutePQTransfer_revertsOnZeroAmount() public {
        uint256 amount = 0;
        uint256 salt = 123456;
        bytes32 commitHash = keccak256(abi.encodePacked(address(this), RECIPIENT, amount, salt));

        ark.commitPQTransfer(commitHash);

        for (uint256 i = 0; i < 7; i++) {
            ark.settleBlockEFSA(MINER, 15_000_000, 0);
        }

        vm.expectRevert("ARK: Amount must be positive");
        ark.executePQTransfer(RECIPIENT, amount, bytes32(salt));
    }

    function testExecutePQTransfer_revertsOnWrongReveal() public {
        uint256 amount = 10 * 10**18;
        uint256 salt = 123456;
        bytes32 commitHash = keccak256(abi.encodePacked(address(this), RECIPIENT, amount, salt));

        ark.commitPQTransfer(commitHash);

        for (uint256 i = 0; i < 7; i++) {
            ark.settleBlockEFSA(MINER, 15_000_000, 0);
        }

        vm.expectRevert("ARK: Invalid reveal preimage");
        ark.executePQTransfer(RECIPIENT, amount, bytes32(uint256(999))); 
    }
}
