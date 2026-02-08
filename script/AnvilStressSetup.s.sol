// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import {Script, console} from "forge-std/Script.sol";
import {Ticket} from "../src/Ticket.sol";
import {MockERC20} from "../src/mocks/MockERC20.sol";

contract AnvilStressSetup is Script {
    uint256 public constant PRICE = 10e18;
    uint256 public constant MAX_SUPPLY = 10_000;
    uint256 public constant BATCH_SIZE = 500;

    function run() external {
        vm.startBroadcast();

        // Deploy MockERC20
        MockERC20 token = new MockERC20("Mock USDT", "USDT");
        console.log("TOKEN_ADDRESS=%s", vm.toString(address(token)));

        // Deploy Ticket directly (no factory needed for stress testing)
        Ticket ticket = new Ticket(
            "Stress Test Event",
            "STRESS",
            address(token),
            PRICE,
            MAX_SUPPLY,
            "https://api.example.com/stress/",
            msg.sender
        );
        console.log("TICKET_ADDRESS=%s", vm.toString(address(ticket)));
        console.log("PRICE=%s", vm.toString(PRICE));
        console.log("MAX_SUPPLY=%s", vm.toString(MAX_SUPPLY));

        // PreMint in batches
        uint256 remaining = MAX_SUPPLY;
        while (remaining > 0) {
            uint256 batch = remaining > BATCH_SIZE ? BATCH_SIZE : remaining;
            ticket.preMint(batch);
            remaining -= batch;
            console.log("PreMinted batch of %s (remaining: %s)", vm.toString(batch), vm.toString(remaining));
        }

        console.log("SETUP_COMPLETE=true");
        vm.stopBroadcast();
    }
}
