// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import {Test, console} from "forge-std/Test.sol";
import {Ticket} from "../src/Ticket.sol";
import {MockERC20} from "../src/mocks/MockERC20.sol";

contract TicketTest is Test {
    Ticket public ticket;
    MockERC20 public token;

    address public owner = address(this);
    address public alice = makeAddr("alice");
    address public bob = makeAddr("bob");

    uint256 public constant MAX_SUPPLY = 100;
    uint256 public constant PRICE = 10e18;
    string public constant BASE_URI = "https://api.example.com/events/1/tickets/";

    function setUp() public {
        token = new MockERC20("Mock USDT", "USDT");
        ticket = new Ticket("Concert A", "TKA", address(token), PRICE, MAX_SUPPLY, BASE_URI, owner);
    }

    function testPreMint() public {
        ticket.preMint(10);
        assertEq(ticket.totalSupply(), 10);
        for (uint256 i = 1; i <= 10; i++) {
            assertEq(ticket.ownerOf(i), address(ticket));
        }
    }

    function testPreMintFullSupply() public {
        ticket.preMint(MAX_SUPPLY);
        assertEq(ticket.totalSupply(), MAX_SUPPLY);
    }

    function testPreMintExceedsMaxSupply() public {
        ticket.preMint(MAX_SUPPLY);
        vm.expectRevert("Exceeds max supply");
        ticket.preMint(1);
    }

    function testPreMintOnlyOwner() public {
        vm.prank(alice);
        vm.expectRevert();
        ticket.preMint(10);
    }

    function testClaim() public {
        ticket.preMint(10);
        token.mint(alice, PRICE);

        vm.startPrank(alice);
        token.approve(address(ticket), PRICE);
        ticket.claim(1);
        vm.stopPrank();

        assertEq(ticket.ownerOf(1), alice);
        assertEq(token.balanceOf(owner), PRICE);
        assertEq(token.balanceOf(alice), 0);
        assertFalse(ticket.isSeatAvailable(1));
    }

    function testClaimEmitsEvent() public {
        ticket.preMint(10);
        token.mint(alice, PRICE);

        vm.startPrank(alice);
        token.approve(address(ticket), PRICE);
        vm.expectEmit(true, true, false, false);
        emit Ticket.SeatClaimed(1, alice);
        ticket.claim(1);
        vm.stopPrank();
    }

    function testClaimAlreadyTaken() public {
        ticket.preMint(10);
        token.mint(alice, PRICE * 2);

        vm.startPrank(alice);
        token.approve(address(ticket), PRICE * 2);
        ticket.claim(1);
        vm.expectRevert("Seat not available");
        ticket.claim(1);
        vm.stopPrank();
    }

    function testClaimInsufficientPayment() public {
        ticket.preMint(10);
        // alice has no tokens

        vm.startPrank(alice);
        token.approve(address(ticket), PRICE);
        vm.expectRevert();
        ticket.claim(1);
        vm.stopPrank();
    }

    function testClaimWithoutApproval() public {
        ticket.preMint(10);
        token.mint(alice, PRICE);

        vm.prank(alice);
        vm.expectRevert();
        ticket.claim(1);
    }

    function testIsSeatAvailable() public {
        // Before minting: not available
        assertFalse(ticket.isSeatAvailable(1));

        // After minting: available
        ticket.preMint(10);
        assertTrue(ticket.isSeatAvailable(1));
        assertTrue(ticket.isSeatAvailable(10));

        // Out of range: not available
        assertFalse(ticket.isSeatAvailable(11));
        assertFalse(ticket.isSeatAvailable(0));

        // After claim: not available
        token.mint(alice, PRICE);
        vm.startPrank(alice);
        token.approve(address(ticket), PRICE);
        ticket.claim(1);
        vm.stopPrank();
        assertFalse(ticket.isSeatAvailable(1));
    }

    function testStartTokenId() public {
        ticket.preMint(1);
        assertEq(ticket.ownerOf(1), address(ticket));

        vm.expectRevert();
        ticket.ownerOf(0);
    }

    function testTokenURI() public {
        ticket.preMint(1);
        string memory uri = ticket.tokenURI(1);
        assertEq(uri, string.concat(BASE_URI, "1"));
    }

    function testSetBaseURI() public {
        ticket.preMint(1);
        string memory newBaseURI = "https://new-api.example.com/tickets/";
        ticket.setBaseURI(newBaseURI);
        assertEq(ticket.tokenURI(1), string.concat(newBaseURI, "1"));
    }

    function testSetBaseURIOnlyOwner() public {
        vm.prank(alice);
        vm.expectRevert();
        ticket.setBaseURI("https://evil.com/");
    }

    function testConcurrencyMock() public {
        uint256 numClaims = 50;
        ticket.preMint(numClaims);

        for (uint256 i = 0; i < numClaims; i++) {
            address user = makeAddr(string.concat("user", vm.toString(i)));
            token.mint(user, PRICE);

            vm.startPrank(user);
            token.approve(address(ticket), PRICE);

            uint256 gasBefore = gasleft();
            ticket.claim(i + 1);
            uint256 gasUsed = gasBefore - gasleft();

            vm.stopPrank();

            if (i % 10 == 0) {
                console.log("Claim", i + 1, "gas:", gasUsed);
            }
        }

        assertEq(ticket.totalSupply(), numClaims);
        for (uint256 i = 0; i < numClaims; i++) {
            assertFalse(ticket.isSeatAvailable(i + 1));
        }
    }
}
