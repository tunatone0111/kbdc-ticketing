// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import {Script, console} from "forge-std/Script.sol";
import {TicketFactory} from "../src/TicketFactory.sol";
import {Ticket} from "../src/Ticket.sol";
import {MockERC20} from "../src/mocks/MockERC20.sol";

contract TicketDemoScript is Script {
    function run() external {
        vm.startBroadcast();

        // Step 1: Deploy infrastructure
        console.log("=== Ticket Demo Script ===");
        console.log("");

        MockERC20 token = new MockERC20("Mock USDT", "USDT");
        console.log("MockERC20 deployed at:", address(token));

        TicketFactory factory = new TicketFactory();
        console.log("TicketFactory deployed at:", address(factory));
        console.log("");

        // Step 2: Create an event
        console.log("Creating event...");
        address ticketAddr = factory.createEvent(
            "KBDC Concert 2026", "KBDC", address(token), 10e18, 100, "https://api.example.com/events/1/tickets/"
        );
        Ticket ticket = Ticket(ticketAddr);
        console.log("Ticket deployed at:", ticketAddr);
        console.log("Owner:", ticket.owner());
        console.log("Max supply:", ticket.maxSupply());
        console.log("");

        // Step 3: PreMint seats
        console.log("PreMinting 20 seats...");
        ticket.preMint(20);
        console.log("Total supply:", ticket.totalSupply());
        console.log("Seat 1 available:", ticket.isSeatAvailable(1));
        console.log("Seat 20 available:", ticket.isSeatAvailable(20));
        console.log("Seat 21 available:", ticket.isSeatAvailable(21));
        console.log("");

        vm.stopBroadcast();

        // Step 4: User claims a seat
        address user1 = vm.addr(1);
        address user2 = vm.addr(2);

        token.mint(user1, 10e18);
        token.mint(user2, 10e18);

        console.log("User1 claiming seat 1...");
        vm.startPrank(user1);
        token.approve(address(ticket), 10e18);
        ticket.claim(1);
        vm.stopPrank();
        console.log("Seat 1 owner:", ticket.ownerOf(1));
        console.log("Seat 1 available:", ticket.isSeatAvailable(1));
        console.log("");

        console.log("User2 claiming seat 5...");
        vm.startPrank(user2);
        token.approve(address(ticket), 10e18);
        ticket.claim(5);
        vm.stopPrank();
        console.log("Seat 5 owner:", ticket.ownerOf(5));
        console.log("");

        // Step 5: Verify token URI
        console.log("Token URI for seat 1:", ticket.tokenURI(1));
        console.log("Token URI for seat 5:", ticket.tokenURI(5));
        console.log("");

        console.log("=== Demo Complete ===");
    }
}
