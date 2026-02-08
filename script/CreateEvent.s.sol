// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import {Script, console} from "forge-std/Script.sol";
import {TicketFactory} from "../src/TicketFactory.sol";
import {Ticket} from "../src/Ticket.sol";

contract CreateEventScript is Script {
    uint256 public constant BATCH_SIZE = 5000;

    function run() external {
        address factory = vm.envAddress("FACTORY");
        address paymentToken = vm.envAddress("PAYMENT_TOKEN");
        uint256 price = vm.envUint("TICKET_PRICE");
        uint256 maxSupply = vm.envUint("MAX_SUPPLY");
        string memory name = vm.envString("EVENT_NAME");
        string memory symbol = vm.envString("EVENT_SYMBOL");
        string memory baseURI = vm.envString("BASE_URI");

        vm.startBroadcast();

        address ticketAddr = TicketFactory(factory).createEvent(name, symbol, paymentToken, price, maxSupply, baseURI);
        console.log("Ticket deployed at:", ticketAddr);

        Ticket ticket = Ticket(ticketAddr);

        uint256 totalBatches = maxSupply / BATCH_SIZE;
        for (uint256 i = 0; i < totalBatches; i++) {
            ticket.preMint(BATCH_SIZE);
            console.log("Batch", i + 1, "minted");
        }
        uint256 remaining = maxSupply % BATCH_SIZE;
        if (remaining > 0) {
            ticket.preMint(remaining);
            console.log("Final batch minted:", remaining);
        }

        vm.stopBroadcast();
    }
}
