// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import {Test} from "forge-std/Test.sol";
import {TicketFactory} from "../src/TicketFactory.sol";
import {Ticket} from "../src/Ticket.sol";
import {MockERC20} from "../src/mocks/MockERC20.sol";

contract TicketFactoryTest is Test {
    TicketFactory public factory;
    MockERC20 public token;

    address public alice = makeAddr("alice");
    address public bob = makeAddr("bob");

    uint256 public constant PRICE = 10e18;
    uint256 public constant MAX_SUPPLY = 1000;

    function setUp() public {
        factory = new TicketFactory();
        token = new MockERC20("Mock USDT", "USDT");
    }

    function testCreateEvent() public {
        address eventAddr =
            factory.createEvent("Concert A", "TKA", address(token), PRICE, MAX_SUPPLY, "https://api.example.com/");
        assertTrue(eventAddr != address(0));
        assertEq(factory.getEventCount(), 1);
        assertEq(factory.events(0), eventAddr);
    }

    function testCreateEventEmitsEvent() public {
        vm.expectEmit(false, true, false, true);
        emit TicketFactory.EventCreated(address(0), address(this), "Concert A", MAX_SUPPLY);
        factory.createEvent("Concert A", "TKA", address(token), PRICE, MAX_SUPPLY, "https://api.example.com/");
    }

    function testCreatorIsOwner() public {
        vm.prank(alice);
        address eventAddr =
            factory.createEvent("Concert A", "TKA", address(token), PRICE, MAX_SUPPLY, "https://api.example.com/");
        Ticket ticket = Ticket(eventAddr);
        assertEq(ticket.owner(), alice);
    }

    function testCreateMultipleEvents() public {
        factory.createEvent("Concert A", "TKA", address(token), PRICE, 1000, "https://api.example.com/a/");
        factory.createEvent("Concert B", "TKB", address(token), PRICE, 2000, "https://api.example.com/b/");
        factory.createEvent("Concert C", "TKC", address(token), PRICE, 500, "https://api.example.com/c/");

        assertEq(factory.getEventCount(), 3);
        address[] memory allEvents = factory.getEvents();
        assertEq(allEvents.length, 3);

        Ticket ticketB = Ticket(allEvents[1]);
        assertEq(ticketB.maxSupply(), 2000);
    }

    function testAnyoneCanCreate() public {
        vm.prank(alice);
        address event1 = factory.createEvent("Alice Event", "AE", address(token), PRICE, 100, "https://alice.com/");

        vm.prank(bob);
        address event2 = factory.createEvent("Bob Event", "BE", address(token), PRICE, 200, "https://bob.com/");

        assertEq(factory.getEventCount(), 2);
        assertEq(Ticket(event1).owner(), alice);
        assertEq(Ticket(event2).owner(), bob);
    }

    function testEndToEnd() public {
        // 1. Create event via factory
        vm.prank(alice);
        address eventAddr = factory.createEvent("Concert", "TK", address(token), PRICE, 100, "https://api.example.com/");
        Ticket ticket = Ticket(eventAddr);

        // 2. Owner preMints seats
        vm.prank(alice);
        ticket.preMint(50);
        assertEq(ticket.totalSupply(), 50);

        // 3. Bob claims a seat
        token.mint(bob, PRICE);
        vm.startPrank(bob);
        token.approve(address(ticket), PRICE);
        ticket.claim(1);
        vm.stopPrank();

        assertEq(ticket.ownerOf(1), bob);
        assertEq(token.balanceOf(alice), PRICE);
        assertFalse(ticket.isSeatAvailable(1));
        assertTrue(ticket.isSeatAvailable(2));
    }
}
