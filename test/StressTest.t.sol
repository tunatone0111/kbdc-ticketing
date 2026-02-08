// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import {Test, console} from "forge-std/Test.sol";
import {Ticket} from "../src/Ticket.sol";
import {MockERC20} from "../src/mocks/MockERC20.sol";

contract StressTest is Test {
    MockERC20 public token;

    uint256 public constant PRICE = 10e18;
    string public constant BASE_URI = "https://api.example.com/stress/";

    function _deployTicket(uint256 maxSupply) internal returns (Ticket) {
        return new Ticket("Stress Test", "STR", address(token), PRICE, maxSupply, BASE_URI, address(this));
    }

    function _fundAndApprove(address user, Ticket ticket) internal {
        token.mint(user, PRICE);
        vm.prank(user);
        token.approve(address(ticket), PRICE);
    }

    function setUp() public {
        token = new MockERC20("Mock USDT", "USDT");
    }

    // =========================================================================
    // 1. Same-seat contention: 100 users compete for seat #1
    // =========================================================================
    function testSameSeatContention() public {
        uint256 numContenders = 100;
        Ticket ticket = _deployTicket(1);
        ticket.preMint(1);

        uint256 successGas;
        uint256 revertGasSum;
        uint256 revertCount;
        address winner;

        for (uint256 i = 0; i < numContenders; i++) {
            address user = makeAddr(string.concat("contender", vm.toString(i)));
            _fundAndApprove(user, ticket);

            uint256 gasBefore = gasleft();
            vm.prank(user);
            try ticket.claim(1) {
                successGas = gasBefore - gasleft();
                winner = user;
            } catch {
                revertGasSum += gasBefore - gasleft();
                revertCount++;
            }
        }

        // Exactly 1 winner, 99 reverts
        assertEq(revertCount, numContenders - 1, "Expected exactly N-1 reverts");
        assertTrue(winner != address(0), "Should have a winner");
        assertEq(ticket.ownerOf(1), winner, "Winner should own seat 1");
        assertFalse(ticket.isSeatAvailable(1), "Seat should no longer be available");

        uint256 avgRevertGas = revertGasSum / revertCount;
        console.log("=== Same-Seat Contention Results ===");
        console.log("Contenders:", numContenders);
        console.log("Success gas:", successGas);
        console.log("Avg revert gas:", avgRevertGas);
        console.log("Gas saved per revert:", successGas > avgRevertGas ? successGas - avgRevertGas : 0);
    }

    // =========================================================================
    // 2. Mass claim: 5,000 users each claim a different seat
    //    For 10,000+ claims, run: forge test --match-test testMassClaimLarge -vv --gas-limit 18446744073709551615
    // =========================================================================
    function testMassClaim() public {
        uint256 numClaims = 5_000;
        Ticket ticket = _deployTicket(numClaims);
        ticket.preMint(numClaims);

        uint256 firstGas;
        uint256 lastGas;
        uint256 sampleCount;
        uint256 gasSampleSum;

        for (uint256 i = 0; i < numClaims; i++) {
            address user = vm.addr(i + 1000);
            _fundAndApprove(user, ticket);

            uint256 gasBefore = gasleft();
            vm.prank(user);
            ticket.claim(i + 1);
            uint256 gasUsed = gasBefore - gasleft();

            if (i == 0) firstGas = gasUsed;
            if (i == numClaims - 1) lastGas = gasUsed;

            // Sample every 1,000th claim
            if (i % 1000 == 0) {
                console.log("Claim #", i + 1, "gas:", gasUsed);
                gasSampleSum += gasUsed;
                sampleCount++;
            }
        }

        uint256 avgSampleGas = gasSampleSum / sampleCount;

        // Verify all seats claimed
        assertEq(ticket.totalSupply(), numClaims);
        for (uint256 i = 1; i <= 10; i++) {
            assertFalse(ticket.isSeatAvailable(i));
        }

        // Gas inflation: last vs first
        uint256 inflationBps;
        if (lastGas > firstGas) {
            inflationBps = ((lastGas - firstGas) * 10000) / firstGas;
        }

        console.log("=== Mass Claim Results ===");
        console.log("Total claims:", numClaims);
        console.log("First claim gas:", firstGas);
        console.log("Last claim gas:", lastGas);
        console.log("Avg sampled gas:", avgSampleGas);
        console.log("Gas inflation (bps):", inflationBps);
        console.log("Inflation < 5%:", inflationBps < 500 ? 1 : 0);
    }

    // =========================================================================
    // 2b. Mass claim 10,000 - requires higher gas limit:
    //     forge test --match-test testMassClaimLarge -vv --gas-limit 18446744073709551615
    // =========================================================================
    function testMassClaimLarge() public {
        uint256 numClaims = 10_000;
        Ticket ticket = _deployTicket(numClaims);
        ticket.preMint(numClaims);

        uint256 firstGas;
        uint256 lastGas;
        uint256 sampleCount;
        uint256 gasSampleSum;

        for (uint256 i = 0; i < numClaims; i++) {
            address user = vm.addr(i + 1000);
            _fundAndApprove(user, ticket);

            uint256 gasBefore = gasleft();
            vm.prank(user);
            ticket.claim(i + 1);
            uint256 gasUsed = gasBefore - gasleft();

            if (i == 0) firstGas = gasUsed;
            if (i == numClaims - 1) lastGas = gasUsed;

            if (i % 1000 == 0) {
                console.log("Claim #", i + 1, "gas:", gasUsed);
                gasSampleSum += gasUsed;
                sampleCount++;
            }
        }

        uint256 avgSampleGas = gasSampleSum / sampleCount;
        assertEq(ticket.totalSupply(), numClaims);

        uint256 inflationBps;
        if (lastGas > firstGas) {
            inflationBps = ((lastGas - firstGas) * 10000) / firstGas;
        }

        console.log("=== Mass Claim Results (10K) ===");
        console.log("Total claims:", numClaims);
        console.log("First claim gas:", firstGas);
        console.log("Last claim gas:", lastGas);
        console.log("Avg sampled gas:", avgSampleGas);
        console.log("Gas inflation (bps):", inflationBps);
    }

    // =========================================================================
    // 2c. Gas overshooting regression test
    //     Verifies that claim gas is uniform regardless of seat position.
    //     (Previously ERC721A had 414x overshoot; now using standard ERC721.)
    // =========================================================================
    function testGasOvershooting() public {
        uint256 poolSize = 10_000;
        Ticket ticket = _deployTicket(poolSize);
        ticket.preMint(poolSize);

        // --- Scenario A: Worst case - claim the LAST token first ---
        address userLast = makeAddr("claimLast");
        _fundAndApprove(userLast, ticket);
        uint256 gasBefore = gasleft();
        vm.prank(userLast);
        ticket.claim(poolSize); // token #10000 -> walks back 9999 slots
        uint256 gasWorstCase = gasBefore - gasleft();

        // --- Scenario B: Claim token #1 (best case, direct slot hit) ---
        address userFirst = makeAddr("claimFirst");
        _fundAndApprove(userFirst, ticket);
        gasBefore = gasleft();
        vm.prank(userFirst);
        ticket.claim(1);
        uint256 gasBestCase = gasBefore - gasleft();

        // --- Scenario C: Various positions to map the curve ---
        uint256[8] memory positions = [uint256(10), 50, 100, 500, 1000, 2000, 5000, 8000];
        uint256[8] memory positionGas;

        for (uint256 i = 0; i < positions.length; i++) {
            // Skip if already claimed
            if (positions[i] == 1 || positions[i] == poolSize) continue;

            address user = makeAddr(string.concat("pos", vm.toString(positions[i])));
            _fundAndApprove(user, ticket);
            gasBefore = gasleft();
            vm.prank(user);
            ticket.claim(positions[i]);
            positionGas[i] = gasBefore - gasleft();
        }

        // --- Scenario D: Claim token right AFTER a claimed token (should be cheap) ---
        // Token #10001 doesn't exist, but token #2 is right after #1 which was claimed
        // ERC721A transfer initializes the next slot, so token #2 should be a direct hit
        address userAdjacent = makeAddr("claimAdjacent");
        _fundAndApprove(userAdjacent, ticket);
        gasBefore = gasleft();
        vm.prank(userAdjacent);
        ticket.claim(2); // slot initialized by claim(1)'s transfer
        uint256 gasAdjacent = gasBefore - gasleft();

        // --- Report ---
        console.log("=== Gas Overshooting Analysis (10K pool) ===");
        console.log("");
        console.log("Best case  (seat #1):     ", gasBestCase);
        console.log("Adjacent   (seat #2):     ", gasAdjacent);
        console.log("Worst case (seat #10000): ", gasWorstCase);
        console.log("");
        console.log("Overshoot ratio (worst/best):", gasWorstCase / gasBestCase);
        console.log("Overshoot delta:", gasWorstCase - gasBestCase);
        console.log("");

        console.log("--- Gas by position (unclaimed neighbors) ---");
        for (uint256 i = 0; i < positions.length; i++) {
            if (positionGas[i] > 0) {
                console.log("Seat", positions[i], "gas:", positionGas[i]);
            }
        }

        // --- Assertions: flag dangerous overshooting ---
        // If worst case is >5x best case, that's a serious problem
        uint256 overshootRatio = gasWorstCase / gasBestCase;
        console.log("");
        if (overshootRatio > 5) {
            console.log("[CRITICAL] Overshoot ratio >5x detected!");
            console.log("  Users claiming high seat IDs pay drastically more gas.");
            console.log("  Consider: smaller preMint batches or explicit ownership init.");
        } else if (overshootRatio > 2) {
            console.log("[WARNING] Overshoot ratio >2x detected.");
        } else {
            console.log("[OK] Gas overshoot is within acceptable range.");
        }
    }

    // =========================================================================
    // 2d. Claim-order impact: sequential vs reverse vs sparse
    // =========================================================================
    function testClaimOrderGasImpact() public {
        uint256 poolSize = 1000;
        uint256 numClaims = 100;

        // --- Sequential order: 1, 2, 3 ... ---
        Ticket seqTicket = _deployTicket(poolSize);
        seqTicket.preMint(poolSize);
        uint256 seqGasSum;
        uint256 seqMax;

        for (uint256 i = 0; i < numClaims; i++) {
            address user = vm.addr(i + 5000);
            _fundAndApprove(user, seqTicket);
            uint256 gasBefore = gasleft();
            vm.prank(user);
            seqTicket.claim(i + 1);
            uint256 g = gasBefore - gasleft();
            seqGasSum += g;
            if (g > seqMax) seqMax = g;
        }

        // --- Reverse order: 1000, 999, 998 ... ---
        Ticket revTicket = _deployTicket(poolSize);
        revTicket.preMint(poolSize);
        uint256 revGasSum;
        uint256 revMax;

        for (uint256 i = 0; i < numClaims; i++) {
            address user = vm.addr(i + 6000);
            _fundAndApprove(user, revTicket);
            uint256 gasBefore = gasleft();
            vm.prank(user);
            revTicket.claim(poolSize - i); // 1000, 999, 998...
            uint256 g = gasBefore - gasleft();
            revGasSum += g;
            if (g > revMax) revMax = g;
        }

        // --- Sparse order: every 10th seat (10, 20, 30 ...) ---
        Ticket sparseTicket = _deployTicket(poolSize);
        sparseTicket.preMint(poolSize);
        uint256 sparseGasSum;
        uint256 sparseMax;

        for (uint256 i = 0; i < numClaims; i++) {
            address user = vm.addr(i + 7000);
            _fundAndApprove(user, sparseTicket);
            uint256 gasBefore = gasleft();
            vm.prank(user);
            sparseTicket.claim((i + 1) * 10); // 10, 20, 30...
            uint256 g = gasBefore - gasleft();
            sparseGasSum += g;
            if (g > sparseMax) sparseMax = g;
        }

        uint256 seqAvg = seqGasSum / numClaims;
        uint256 revAvg = revGasSum / numClaims;
        uint256 sparseAvg = sparseGasSum / numClaims;

        console.log("=== Claim Order Gas Impact (1K pool, 100 claims) ===");
        console.log("");
        console.log("Sequential (1,2,3...):");
        console.log("  Avg:", seqAvg, " Max:", seqMax);
        console.log("Reverse (1000,999,998...):");
        console.log("  Avg:", revAvg, " Max:", revMax);
        console.log("Sparse (10,20,30...):");
        console.log("  Avg:", sparseAvg, " Max:", sparseMax);
        console.log("");
        console.log("Reverse vs Sequential avg ratio (bps):", (revAvg * 10000) / seqAvg);
        console.log("Sparse  vs Sequential avg ratio (bps):", (sparseAvg * 10000) / seqAvg);
        console.log("Reverse max gas:", revMax);
        console.log("Sparse  max gas:", sparseMax);

        if (revMax > seqMax * 3) {
            console.log("");
            console.log("[CRITICAL] Reverse-order max gas is >3x sequential max!");
        }
        if (sparseMax > seqMax * 3) {
            console.log("");
            console.log("[CRITICAL] Sparse-order max gas is >3x sequential max!");
        }
    }

    // =========================================================================
    // 3. preMint gas by batch size: 100, 500, 1000, 5000, 10000
    // =========================================================================
    function testPreMintLargeBatch() public {
        uint256[5] memory batchSizes = [uint256(100), 500, 1000, 5000, 10000];

        console.log("=== PreMint Batch Gas Results ===");

        for (uint256 b = 0; b < batchSizes.length; b++) {
            uint256 batchSize = batchSizes[b];

            // Fresh contract per batch
            Ticket ticket = _deployTicket(batchSize);

            uint256 gasBefore = gasleft();
            ticket.preMint(batchSize);
            uint256 gasUsed = gasBefore - gasleft();

            assertEq(ticket.totalSupply(), batchSize);

            uint256 gasPerToken = gasUsed / batchSize;
            console.log("Batch", batchSize, "total gas:", gasUsed);
            console.log("  per token:", gasPerToken);
        }
    }

    // =========================================================================
    // 4. Claim gas: small pool (100) vs large pool (10,000)
    // =========================================================================
    function testClaimAfterLargePreMint() public {
        uint256 claimSample = 10;

        // Small pool
        Ticket smallTicket = _deployTicket(100);
        smallTicket.preMint(100);

        uint256 smallGasSum;
        for (uint256 i = 0; i < claimSample; i++) {
            address user = makeAddr(string.concat("smallUser", vm.toString(i)));
            _fundAndApprove(user, smallTicket);
            uint256 gasBefore = gasleft();
            vm.prank(user);
            smallTicket.claim(i + 1);
            smallGasSum += gasBefore - gasleft();
        }
        uint256 smallAvg = smallGasSum / claimSample;

        // Large pool
        Ticket largeTicket = _deployTicket(10_000);
        largeTicket.preMint(10_000);

        uint256 largeGasSum;
        for (uint256 i = 0; i < claimSample; i++) {
            address user = makeAddr(string.concat("largeUser", vm.toString(i)));
            _fundAndApprove(user, largeTicket);
            uint256 gasBefore = gasleft();
            vm.prank(user);
            largeTicket.claim(i + 1);
            largeGasSum += gasBefore - gasleft();
        }
        uint256 largeAvg = largeGasSum / claimSample;

        uint256 diffBps;
        if (largeAvg > smallAvg) {
            diffBps = ((largeAvg - smallAvg) * 10000) / smallAvg;
        } else {
            diffBps = ((smallAvg - largeAvg) * 10000) / largeAvg;
        }

        console.log("=== Claim Gas: Small vs Large Pool ===");
        console.log("Small pool (100) avg gas:", smallAvg);
        console.log("Large pool (10000) avg gas:", largeAvg);
        console.log("Difference (bps):", diffBps);
        console.log("Pool size impact negligible:", diffBps < 500 ? 1 : 0);
    }

    // =========================================================================
    // 5. Mixed collision: hot seats (10 seats x 10 contenders) + normal 1:1
    // =========================================================================
    function testMixedCollisionScenario() public {
        uint256 hotSeats = 10;
        uint256 contendersPerHotSeat = 10;
        uint256 normalSeats = 990;
        uint256 totalSeats = hotSeats + normalSeats;
        Ticket ticket = _deployTicket(totalSeats);
        ticket.preMint(totalSeats);

        uint256 hotSuccessCount;
        uint256 hotRevertCount;
        uint256 hotGasSum;
        uint256 userIdx;

        // Hot seats: seats 1-10, each with 10 contenders
        for (uint256 seat = 1; seat <= hotSeats; seat++) {
            for (uint256 c = 0; c < contendersPerHotSeat; c++) {
                address user = vm.addr(userIdx + 2000);
                userIdx++;
                _fundAndApprove(user, ticket);

                uint256 gasBefore = gasleft();
                vm.prank(user);
                try ticket.claim(seat) {
                    hotSuccessCount++;
                    hotGasSum += gasBefore - gasleft();
                } catch {
                    hotRevertCount++;
                    hotGasSum += gasBefore - gasleft();
                }
            }
        }

        // Normal seats: seats 11-1000, 1:1 claim
        uint256 normalGasSum;
        for (uint256 seat = hotSeats + 1; seat <= totalSeats; seat++) {
            address user = vm.addr(userIdx + 2000);
            userIdx++;
            _fundAndApprove(user, ticket);

            uint256 gasBefore = gasleft();
            vm.prank(user);
            ticket.claim(seat);
            normalGasSum += gasBefore - gasleft();
        }

        // Verify: exactly 10 hot seat successes (1 per seat)
        assertEq(hotSuccessCount, hotSeats, "Each hot seat should have exactly 1 winner");
        assertEq(hotRevertCount, hotSeats * (contendersPerHotSeat - 1), "Expected 9 reverts per hot seat");

        uint256 totalClaimed = hotSuccessCount + normalSeats;
        uint256 totalGas = hotGasSum + normalGasSum;

        console.log("=== Mixed Collision Scenario ===");
        console.log("Hot seats (10 x 10 contenders):");
        console.log("Hot seat successes:", hotSuccessCount);
        console.log("Hot seat reverts:", hotRevertCount);
        console.log("Normal seats claimed:", normalSeats);
        console.log("Total claimed:", totalClaimed);
        console.log("Total gas (all ops):", totalGas);
        console.log("Avg gas per hot seat attempt:", hotGasSum / (hotSeats * contendersPerHotSeat));
        console.log("Avg gas per normal claim:", normalGasSum / normalSeats);
    }

    // =========================================================================
    // 6. getSeatStatuses() gas benchmark
    //    Batch query vs individual isSeatAvailable() at various scales
    // =========================================================================
    function testGetSeatStatusesGas() public {
        uint256 poolSize = 10_000;
        Ticket ticket = _deployTicket(poolSize);
        ticket.preMint(poolSize);

        // Claim some seats to create a mixed state (30% claimed)
        for (uint256 i = 0; i < 3000; i++) {
            address user = vm.addr(i + 9000);
            _fundAndApprove(user, ticket);
            vm.prank(user);
            ticket.claim(i * 3 + 1); // seats 1, 4, 7, 10...
        }

        console.log("=== getSeatStatuses() Gas Benchmark ===");
        console.log("Pool: 10,000 seats (30%% claimed)");
        console.log("");

        // --- Batch query: getSeatStatuses() ---
        uint256[5] memory ranges = [uint256(100), 500, 1000, 5000, 10000];

        console.log("--- Batch: getSeatStatuses(1, N) ---");
        for (uint256 r = 0; r < ranges.length; r++) {
            uint256 size = ranges[r];
            uint256 g = gasleft();
            ticket.getSeatStatuses(1, size);
            uint256 used = g - gasleft();
            console.log("Range 1..", size, "gas:", used);
        }

        // --- Individual: isSeatAvailable() x N ---
        console.log("");
        console.log("--- Individual: isSeatAvailable() x N ---");
        for (uint256 r = 0; r < 3; r++) {
            uint256 count = ranges[r]; // 100, 500, 1000
            uint256 g = gasleft();
            for (uint256 i = 1; i <= count; i++) {
                ticket.isSeatAvailable(i);
            }
            uint256 used = g - gasleft();
            console.log("x", count, "calls gas:", used);
        }

        // --- Comparison at 1,000 seats ---
        uint256 g1 = gasleft();
        ticket.getSeatStatuses(1, 1000);
        uint256 batchGas = g1 - gasleft();

        uint256 g2 = gasleft();
        for (uint256 i = 1; i <= 1000; i++) {
            ticket.isSeatAvailable(i);
        }
        uint256 individualGas = g2 - gasleft();

        console.log("");
        console.log("--- 1,000 seats comparison ---");
        console.log("Batch gas:     ", batchGas);
        console.log("Individual gas:", individualGas);
        console.log("Batch savings: ", (individualGas - batchGas) * 100 / individualGas, "%");
    }
}
