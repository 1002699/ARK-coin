// SPDX-License-Identifier: MIT
pragma solidity ^0.8.20;

import {Script, console} from "forge-std/Script.sol";
import {ARKCurrencyProtocol} from "../contracts/ARKCurrencyProtocol.sol";

contract DeployARK is Script {
    function run() external {
        uint256 pk = vm.envUint("PRIVATE_KEY");
        address deployer = vm.addr(pk);
        vm.startBroadcast(pk);

        ARKCurrencyProtocol ark = new ARKCurrencyProtocol(deployer);

        console.log("ARK deployed at:", address(ark));
        console.log("Initial supply:", ark.totalSupply() / 1e18, "ARK");
        console.log("Initial base fee:", ark.currentBaseFee(), "wei");
        console.log("Owner:", ark.owner());

        vm.stopBroadcast();
    }
}
