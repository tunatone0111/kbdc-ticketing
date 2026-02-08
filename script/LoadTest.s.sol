// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import {Script, console} from "forge-std/Script.sol";
import {TicketFactory} from "../src/TicketFactory.sol";
import {Ticket} from "../src/Ticket.sol";
import {MockERC20} from "../src/mocks/MockERC20.sol";

contract LoadTestScript is Script {
    uint256 public constant NUM_CLAIMS = 100;
    uint256 public constant PRICE = 10e18;
    uint256 public constant MAX_SUPPLY = 200;

    function run() external {
        vm.startBroadcast();

        // Deploy infrastructure
        MockERC20 token = new MockERC20("Mock USDT", "USDT");
        console.log("MockERC20 deployed at:", address(token));

        TicketFactory factory = new TicketFactory();
        console.log("TicketFactory deployed at:", address(factory));

        // Create event
        address ticketAddr = factory.createEvent(
            "Load Test Event", "LTE", address(token), PRICE, MAX_SUPPLY, "https://api.example.com/loadtest/"
        );
        Ticket ticket = Ticket(ticketAddr);
        console.log("Ticket deployed at:", ticketAddr);

        // PreMint all seats
        ticket.preMint(MAX_SUPPLY);
        console.log("PreMinted", MAX_SUPPLY, "seats");

        vm.stopBroadcast();

        // Simulate claims from different users
        console.log("");
        console.log("=== Starting claim simulation ===");

        for (uint256 i = 0; i < NUM_CLAIMS; i++) {
            address user = vm.addr(i + 100);
            token.mint(user, PRICE);

            vm.startPrank(user);
            token.approve(address(ticket), PRICE);

            uint256 gasBefore = gasleft();
            ticket.claim(i + 1);
            uint256 gasUsed = gasBefore - gasleft();

            vm.stopPrank();

            if (i % 20 == 0) {
                console.log("Claim", i + 1, "gas:", gasUsed);
            }
        }

        console.log("");
        console.log("=== Load test complete ===");
        console.log("Total claims:", NUM_CLAIMS);
        console.log("Remaining available:", MAX_SUPPLY - NUM_CLAIMS);
    }
}
