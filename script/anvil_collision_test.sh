#!/usr/bin/env bash
# =============================================================================
# Anvil Collision Test - Same Seat Competition
# =============================================================================
# 200 users simultaneously attempt to claim seat #1.
# Verifies exactly 1 success and measures latency differences.
# =============================================================================

set -euo pipefail

# ---- Configuration ----
BLOCK_TIME="${BLOCK_TIME:-1}"
NUM_CONTENDERS="${NUM_CONTENDERS:-200}"
PARALLEL_JOBS="${PARALLEL_JOBS:-100}"
ANVIL_PORT="${ANVIL_PORT:-8546}"
TARGET_SEAT="${TARGET_SEAT:-1}"
RPC_URL="http://127.0.0.1:${ANVIL_PORT}"

# Anvil default deployer
DEPLOYER_KEY="0xac0974bec39a17e36ba4a6b4d238ff944bacb478cbed5efcae784d7bf4f2ff80"
DEPLOYER_ADDR="0xf39Fd6e51aad88F6F4ce6aB8827279cffFb92266"

# Output directory
RESULTS_DIR="stress_results"
mkdir -p "$RESULTS_DIR"

TX_LOG="$RESULTS_DIR/collision_transactions.log"
SUMMARY="$RESULTS_DIR/collision_summary.txt"
ANVIL_LOG="$RESULTS_DIR/collision_anvil.log"
WALLETS_FILE="$RESULTS_DIR/collision_wallets.txt"

# ---- Cleanup trap ----
ANVIL_PID=""
cleanup() {
    echo ""
    echo "[*] Cleaning up..."
    if [ -n "$ANVIL_PID" ] && kill -0 "$ANVIL_PID" 2>/dev/null; then
        kill "$ANVIL_PID" 2>/dev/null || true
        wait "$ANVIL_PID" 2>/dev/null || true
    fi
    echo "[*] Done."
}
trap cleanup EXIT

# ---- Helper: check command availability ----
check_deps() {
    local missing=()
    for cmd in forge cast anvil jq; do
        if ! command -v "$cmd" &>/dev/null; then
            missing+=("$cmd")
        fi
    done
    if [ ${#missing[@]} -gt 0 ]; then
        echo "[!] Missing dependencies: ${missing[*]}"
        exit 1
    fi
}

# ---- Helper: check if parallel is available ----
has_parallel() {
    command -v parallel &>/dev/null
}

# ---- Step 1: Start Anvil ----
start_anvil() {
    echo "[1/6] Starting Anvil (block time: ${BLOCK_TIME}s, port: ${ANVIL_PORT})..."

    if lsof -ti :"$ANVIL_PORT" &>/dev/null; then
        echo "  Killing existing process on port $ANVIL_PORT..."
        lsof -ti :"$ANVIL_PORT" | xargs kill -9 2>/dev/null || true
        sleep 1
    fi

    anvil -b "$BLOCK_TIME" -p "$ANVIL_PORT" > "$ANVIL_LOG" 2>&1 &
    ANVIL_PID=$!

    local retries=30
    while ! cast block-number -r "$RPC_URL" &>/dev/null; do
        retries=$((retries - 1))
        if [ $retries -le 0 ]; then
            echo "[!] Anvil failed to start. Check $ANVIL_LOG"
            exit 1
        fi
        sleep 0.2
    done
    echo "  Anvil started (PID: $ANVIL_PID)"
}

# ---- Step 2: Deploy contracts ----
deploy_contracts() {
    echo "[2/6] Deploying contracts..."

    local deploy_output
    deploy_output=$(forge script script/AnvilStressSetup.s.sol:AnvilStressSetup \
        -f "$RPC_URL" \
        --private-key "$DEPLOYER_KEY" \
        --broadcast \
        -v 2>&1)

    TOKEN_ADDRESS=$(echo "$deploy_output" | grep "TOKEN_ADDRESS=" | head -1 | sed 's/.*TOKEN_ADDRESS=//')
    TICKET_ADDRESS=$(echo "$deploy_output" | grep "TICKET_ADDRESS=" | head -1 | sed 's/.*TICKET_ADDRESS=//')
    TICKET_PRICE=$(echo "$deploy_output" | grep "PRICE=" | head -1 | sed 's/.*PRICE=//')

    if [ -z "$TOKEN_ADDRESS" ] || [ -z "$TICKET_ADDRESS" ]; then
        echo "[!] Failed to parse contract addresses."
        echo "$deploy_output"
        exit 1
    fi

    echo "  Token:  $TOKEN_ADDRESS"
    echo "  Ticket: $TICKET_ADDRESS"
}

# ---- Step 3: Generate wallets ----
generate_wallets() {
    echo "[3/6] Generating $NUM_CONTENDERS wallets..."
    > "$WALLETS_FILE"

    for i in $(seq 1 "$NUM_CONTENDERS"); do
        local hex_key
        hex_key=$(printf "0x%064x" $((i + 50000)))
        local addr
        addr=$(cast wallet address "$hex_key" 2>/dev/null)
        echo "$hex_key,$addr" >> "$WALLETS_FILE"
    done

    echo "  Generated $NUM_CONTENDERS wallets"
}

# ---- Step 4: Fund wallets ----
fund_single_wallet() {
    local line="$1"
    local privkey addr
    privkey=$(echo "$line" | cut -d',' -f1)
    addr=$(echo "$line" | cut -d',' -f2)

    cast send "$addr" \
        -r "$RPC_URL" \
        --private-key "$DEPLOYER_KEY" \
        --value 0.1ether \
        > /dev/null 2>&1

    cast send "$TOKEN_ADDRESS" \
        "mint(address,uint256)" "$addr" "$TICKET_PRICE" \
        -r "$RPC_URL" \
        --private-key "$DEPLOYER_KEY" \
        > /dev/null 2>&1

    cast send "$TOKEN_ADDRESS" \
        "approve(address,uint256)" "$TICKET_ADDRESS" "$TICKET_PRICE" \
        -r "$RPC_URL" \
        --private-key "$privkey" \
        > /dev/null 2>&1
}
export -f fund_single_wallet

fund_wallets() {
    echo "[4/6] Funding wallets..."
    export RPC_URL TOKEN_ADDRESS TICKET_ADDRESS TICKET_PRICE DEPLOYER_KEY

    if has_parallel; then
        parallel -j "$PARALLEL_JOBS" fund_single_wallet :::: "$WALLETS_FILE"
    else
        local count=0
        while IFS= read -r line; do
            fund_single_wallet "$line" &
            count=$((count + 1))
            if [ $((count % PARALLEL_JOBS)) -eq 0 ]; then
                wait
            fi
        done < "$WALLETS_FILE"
        wait
    fi

    echo "  Funded $NUM_CONTENDERS wallets"
}

# ---- Step 5: All contenders claim the SAME seat simultaneously ----
claim_seat() {
    local line="$1"
    local seat_id="$2"
    local privkey
    privkey=$(echo "$line" | cut -d',' -f1)

    local start_ms
    start_ms=$(date +%s%3N 2>/dev/null || python3 -c 'import time; print(int(time.time()*1000))')

    local result
    if result=$(cast send "$TICKET_ADDRESS" \
        "claim(uint256)" "$seat_id" \
        -r "$RPC_URL" \
        --private-key "$privkey" \
        2>&1); then
        local end_ms
        end_ms=$(date +%s%3N 2>/dev/null || python3 -c 'import time; print(int(time.time()*1000))')
        local latency=$((end_ms - start_ms))
        echo "SUCCESS,$seat_id,$latency"
    else
        local end_ms
        end_ms=$(date +%s%3N 2>/dev/null || python3 -c 'import time; print(int(time.time()*1000))')
        local latency=$((end_ms - start_ms))
        echo "REVERT,$seat_id,$latency"
    fi
}
export -f claim_seat

execute_collision() {
    echo "[5/6] Launching $NUM_CONTENDERS claims for seat #$TARGET_SEAT..."
    echo "STATUS,SEAT_ID,LATENCY_MS" > "$TX_LOG"
    export RPC_URL TICKET_ADDRESS

    local start_time
    start_time=$(date +%s)

    if has_parallel; then
        parallel -j "$PARALLEL_JOBS" "claim_seat {} $TARGET_SEAT" :::: "$WALLETS_FILE" >> "$TX_LOG"
    else
        local count=0
        while IFS= read -r line; do
            claim_seat "$line" "$TARGET_SEAT" >> "$TX_LOG" &
            count=$((count + 1))
            if [ $((count % PARALLEL_JOBS)) -eq 0 ]; then
                wait
            fi
        done < "$WALLETS_FILE"
        wait
    fi

    local end_time
    end_time=$(date +%s)
    TOTAL_DURATION=$((end_time - start_time))
    echo "  Collision test complete in ${TOTAL_DURATION}s"
}

# ---- Step 6: Analyze results ----
analyze_results() {
    echo "[6/6] Analyzing collision results..."

    local total success_count revert_count
    total=$(tail -n +2 "$TX_LOG" | wc -l | tr -d ' ')
    success_count=$(tail -n +2 "$TX_LOG" | grep -c "^SUCCESS" || true)
    revert_count=$(tail -n +2 "$TX_LOG" | grep -c "^REVERT" || true)

    # Latency analysis
    local success_latencies revert_latencies
    success_latencies=$(tail -n +2 "$TX_LOG" | grep "^SUCCESS" | cut -d',' -f3 | sort -n)
    revert_latencies=$(tail -n +2 "$TX_LOG" | grep "^REVERT" | cut -d',' -f3 | sort -n)

    local avg_success_lat=0 avg_revert_lat=0
    if [ -n "$success_latencies" ] && [ "$success_count" -gt 0 ]; then
        avg_success_lat=$(echo "$success_latencies" | awk '{sum+=$1} END {printf "%.0f", sum/NR}')
    fi
    if [ -n "$revert_latencies" ] && [ "$revert_count" -gt 0 ]; then
        avg_revert_lat=$(echo "$revert_latencies" | awk '{sum+=$1} END {printf "%.0f", sum/NR}')

        local revert_p50 revert_p95 revert_p99
        revert_p50=$(echo "$revert_latencies" | sed -n "$((revert_count * 50 / 100))p")
        revert_p95=$(echo "$revert_latencies" | sed -n "$((revert_count * 95 / 100))p")
        revert_p99=$(echo "$revert_latencies" | sed -n "$((revert_count * 99 / 100))p")
    fi

    # Verify seat owner
    local seat_owner
    seat_owner=$(cast call "$TICKET_ADDRESS" "ownerOf(uint256)(address)" "$TARGET_SEAT" -r "$RPC_URL" 2>/dev/null || echo "unknown")

    local seat_available
    seat_available=$(cast call "$TICKET_ADDRESS" "isSeatAvailable(uint256)(bool)" "$TARGET_SEAT" -r "$RPC_URL" 2>/dev/null || echo "unknown")

    local exactly_one="FAIL"
    if [ "$success_count" -eq 1 ]; then
        exactly_one="PASS"
    fi

    cat > "$SUMMARY" <<EOSUMMARY
=============================================================================
  Anvil Collision Test Results (Seat #$TARGET_SEAT)
=============================================================================

Configuration:
  Block time:         ${BLOCK_TIME}s
  Contenders:         $NUM_CONTENDERS
  Target seat:        $TARGET_SEAT
  Parallel jobs:      $PARALLEL_JOBS

Results:
  Total txns:         $total
  Successes:          $success_count
  Reverts:            $revert_count
  Exactly 1 winner:   $exactly_one
  Seat owner:         $seat_owner
  Seat available:     $seat_available
  Duration:           ${TOTAL_DURATION:-0}s

Latency:
  Winner latency:     ${avg_success_lat}ms
  Avg revert latency: ${avg_revert_lat}ms
  Revert P50:         ${revert_p50:-N/A}ms
  Revert P95:         ${revert_p95:-N/A}ms
  Revert P99:         ${revert_p99:-N/A}ms

Files:
  Transaction log:    $TX_LOG
  Anvil log:          $ANVIL_LOG
=============================================================================
EOSUMMARY

    cat "$SUMMARY"

    if [ "$exactly_one" = "PASS" ]; then
        echo ""
        echo "[OK] Exactly 1 winner out of $NUM_CONTENDERS contenders."
    else
        echo ""
        echo "[WARN] Expected exactly 1 success but got $success_count!"
    fi
}

# ---- Main ----
main() {
    echo "============================================="
    echo "  Anvil Collision Test"
    echo "  Contenders: $NUM_CONTENDERS | Seat: #$TARGET_SEAT"
    echo "============================================="
    echo ""

    check_deps
    start_anvil
    deploy_contracts
    generate_wallets
    fund_wallets
    execute_collision
    analyze_results

    echo ""
    echo "[*] Collision test complete. Results in $RESULTS_DIR/"
}

main "$@"
