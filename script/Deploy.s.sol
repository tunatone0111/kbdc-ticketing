// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import {Script, console} from "forge-std/Script.sol";
import {TicketFactory} from "../src/TicketFactory.sol";

contract DeployScript is Script {
    function run() external {
        vm.startBroadcast();
        TicketFactory factory = new TicketFactory();
        console.log("TicketFactory deployed at:", address(factory));
        vm.stopBroadcast();
    }
}
