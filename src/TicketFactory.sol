// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import {Ticket} from "./Ticket.sol";

contract TicketFactory {
    address[] public events;

    event EventCreated(address indexed eventAddress, address indexed creator, string name, uint256 maxSupply);

    function createEvent(
        string memory name_,
        string memory symbol_,
        address paymentToken,
        uint256 price,
        uint256 maxSupply,
        string memory baseURI
    ) external returns (address) {
        Ticket ticket = new Ticket(name_, symbol_, paymentToken, price, maxSupply, baseURI, msg.sender);
        events.push(address(ticket));
        emit EventCreated(address(ticket), msg.sender, name_, maxSupply);
        return address(ticket);
    }

    function getEvents() external view returns (address[] memory) {
        return events;
    }

    function getEventCount() external view returns (uint256) {
        return events.length;
    }
}
