// SPDX-License-Identifier: MIT
pragma solidity ^0.8.20;

import {Script, console} from "forge-std/Script.sol";
import {L2FeeCollector} from "../contracts/L2FeeCollector.sol";

contract DeployFeeCollector is Script {
    function run() external {
        uint256 deployerPrivateKey = vm.envUint("PRIVATE_KEY");
        address sequencerWallet = vm.envAddress("SEQUENCER_ADDRESS");

        vm.startBroadcast(deployerPrivateKey);

        L2FeeCollector collector = new L2FeeCollector(sequencerWallet);

        console.log("L2FeeCollector deployed to:", address(collector));
        console.log("Sequencer destination:", collector.sequencer());

        vm.stopBroadcast();
    }
}
