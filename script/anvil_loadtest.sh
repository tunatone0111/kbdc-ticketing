#!/usr/bin/env bash
# =============================================================================
# Anvil Load Test - Mass Claim Stress Test
# =============================================================================
# Deploys contracts on a local Anvil node, creates test wallets, and
# fires parallel claim transactions to measure TPS, latency, and revert rates.
# =============================================================================

set -euo pipefail

# ---- Configuration ----
BLOCK_TIME="${BLOCK_TIME:-1}"
NUM_USERS="${NUM_USERS:-1000}"
PARALLEL_JOBS="${PARALLEL_JOBS:-50}"
ANVIL_PORT="${ANVIL_PORT:-8545}"
RPC_URL="http://127.0.0.1:${ANVIL_PORT}"

# Anvil default deployer
DEPLOYER_KEY="0xac0974bec39a17e36ba4a6b4d238ff944bacb478cbed5efcae784d7bf4f2ff80"
DEPLOYER_ADDR="0xf39Fd6e51aad88F6F4ce6aB8827279cffFb92266"

# Output directory
RESULTS_DIR="stress_results"
mkdir -p "$RESULTS_DIR"

TX_LOG="$RESULTS_DIR/transactions.log"
SUMMARY="$RESULTS_DIR/summary.txt"
ANVIL_LOG="$RESULTS_DIR/anvil.log"
WALLETS_FILE="$RESULTS_DIR/wallets.txt"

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
        echo "    Install Foundry: curl -L https://foundry.paradigm.xyz | bash && foundryup"
        exit 1
    fi
}

# ---- Helper: check if parallel is available ----
has_parallel() {
    command -v parallel &>/dev/null
}

# ---- Step 1: Start Anvil ----
start_anvil() {
    echo "[1/7] Starting Anvil (block time: ${BLOCK_TIME}s, port: ${ANVIL_PORT})..."

    # Kill any existing anvil on this port
    if lsof -ti :"$ANVIL_PORT" &>/dev/null; then
        echo "  Killing existing process on port $ANVIL_PORT..."
        lsof -ti :"$ANVIL_PORT" | xargs kill -9 2>/dev/null || true
        sleep 1
    fi

    anvil -b "$BLOCK_TIME" -p "$ANVIL_PORT" > "$ANVIL_LOG" 2>&1 &
    ANVIL_PID=$!

    # Wait for Anvil to be ready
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
    echo "[2/7] Deploying contracts..."

    local deploy_output
    deploy_output=$(forge script script/AnvilStressSetup.s.sol:AnvilStressSetup \
        -f "$RPC_URL" \
        --private-key "$DEPLOYER_KEY" \
        --broadcast \
        -v 2>&1)

    # Parse addresses from console.log output
    TOKEN_ADDRESS=$(echo "$deploy_output" | grep "TOKEN_ADDRESS=" | head -1 | sed 's/.*TOKEN_ADDRESS=//')
    TICKET_ADDRESS=$(echo "$deploy_output" | grep "TICKET_ADDRESS=" | head -1 | sed 's/.*TICKET_ADDRESS=//')
    TICKET_PRICE=$(echo "$deploy_output" | grep "PRICE=" | head -1 | sed 's/.*PRICE=//')

    if [ -z "$TOKEN_ADDRESS" ] || [ -z "$TICKET_ADDRESS" ]; then
        echo "[!] Failed to parse contract addresses from deployment output."
        echo "$deploy_output"
        exit 1
    fi

    echo "  Token:  $TOKEN_ADDRESS"
    echo "  Ticket: $TICKET_ADDRESS"
    echo "  Price:  $TICKET_PRICE"
}

# ---- Step 3: Generate wallets ----
generate_wallets() {
    echo "[3/7] Generating $NUM_USERS wallets..."
    > "$WALLETS_FILE"

    for i in $(seq 1 "$NUM_USERS"); do
        # Deterministic keys: offset from 0x100 to avoid Anvil default keys
        local hex_key
        hex_key=$(printf "0x%064x" $((i + 255)))
        local addr
        addr=$(cast wallet address "$hex_key" 2>/dev/null)
        echo "$hex_key,$addr" >> "$WALLETS_FILE"
    done

    echo "  Generated $NUM_USERS wallets"
}

# ---- Step 4: Fund wallets (ETH + ERC20 + approve) ----
fund_single_wallet() {
    local line="$1"
    local privkey addr
    privkey=$(echo "$line" | cut -d',' -f1)
    addr=$(echo "$line" | cut -d',' -f2)

    # Send ETH for gas
    cast send "$addr" \
        -r "$RPC_URL" \
        --private-key "$DEPLOYER_KEY" \
        --value 0.1ether \
        > /dev/null 2>&1

    # Mint ERC20 tokens to user
    cast send "$TOKEN_ADDRESS" \
        "mint(address,uint256)" "$addr" "$TICKET_PRICE" \
        -r "$RPC_URL" \
        --private-key "$DEPLOYER_KEY" \
        > /dev/null 2>&1

    # Approve ticket contract to spend tokens
    cast send "$TOKEN_ADDRESS" \
        "approve(address,uint256)" "$TICKET_ADDRESS" "$TICKET_PRICE" \
        -r "$RPC_URL" \
        --private-key "$privkey" \
        > /dev/null 2>&1
}
export -f fund_single_wallet

fund_wallets() {
    echo "[4/7] Funding wallets (ETH + ERC20 mint + approve)..."
    export RPC_URL TOKEN_ADDRESS TICKET_ADDRESS TICKET_PRICE DEPLOYER_KEY

    if has_parallel; then
        parallel -j "$PARALLEL_JOBS" fund_single_wallet :::: "$WALLETS_FILE"
    else
        # Fallback: batch with background jobs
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

    echo "  Funded $NUM_USERS wallets"
}

# ---- Step 5: Execute claims ----
claim_seat() {
    local line="$1"
    local seat_id="$2"
    local privkey addr
    privkey=$(echo "$line" | cut -d',' -f1)
    addr=$(echo "$line" | cut -d',' -f2)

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

execute_claims() {
    echo "[5/7] Executing $NUM_USERS claims..."
    echo "STATUS,SEAT_ID,LATENCY_MS" > "$TX_LOG"
    export RPC_URL TICKET_ADDRESS

    local start_time
    start_time=$(date +%s)

    if has_parallel; then
        # Each user claims their seat (user N claims seat N)
        paste -d'|' "$WALLETS_FILE" <(seq 1 "$NUM_USERS") | \
        parallel -j "$PARALLEL_JOBS" --colsep '\|' 'claim_seat {1} {2}' >> "$TX_LOG"
    else
        local count=0
        local seat_id=1
        while IFS= read -r line; do
            claim_seat "$line" "$seat_id" >> "$TX_LOG" &
            count=$((count + 1))
            seat_id=$((seat_id + 1))
            if [ $((count % PARALLEL_JOBS)) -eq 0 ]; then
                wait
                echo "  Progress: $count / $NUM_USERS"
            fi
        done < "$WALLETS_FILE"
        wait
    fi

    local end_time
    end_time=$(date +%s)
    TOTAL_DURATION=$((end_time - start_time))
    echo "  Claims complete in ${TOTAL_DURATION}s"
}

# ---- Step 6: Analyze results ----
analyze_results() {
    echo "[6/7] Analyzing results..."

    local total success_count revert_count
    total=$(tail -n +2 "$TX_LOG" | wc -l | tr -d ' ')
    success_count=$(tail -n +2 "$TX_LOG" | grep -c "^SUCCESS" || true)
    revert_count=$(tail -n +2 "$TX_LOG" | grep -c "^REVERT" || true)

    local revert_rate=0
    if [ "$total" -gt 0 ]; then
        revert_rate=$(echo "scale=2; $revert_count * 100 / $total" | bc)
    fi

    # Latency stats (success only)
    local latencies
    latencies=$(tail -n +2 "$TX_LOG" | grep "^SUCCESS" | cut -d',' -f3 | sort -n)

    local avg_latency=0 p50=0 p95=0 p99=0
    if [ -n "$latencies" ] && [ "$success_count" -gt 0 ]; then
        avg_latency=$(echo "$latencies" | awk '{sum+=$1} END {printf "%.0f", sum/NR}')
        p50=$(echo "$latencies" | sed -n "$((success_count * 50 / 100))p")
        p95=$(echo "$latencies" | sed -n "$((success_count * 95 / 100))p")
        p99=$(echo "$latencies" | sed -n "$((success_count * 99 / 100))p")
    fi

    local tps=0
    if [ "${TOTAL_DURATION:-0}" -gt 0 ]; then
        tps=$(echo "scale=1; $success_count / $TOTAL_DURATION" | bc)
    fi

    # Write summary
    cat > "$SUMMARY" <<EOSUMMARY
=============================================================================
  Anvil Load Test Results
=============================================================================

Configuration:
  Block time:     ${BLOCK_TIME}s
  Users:          $NUM_USERS
  Parallel jobs:  $PARALLEL_JOBS

Results:
  Total txns:     $total
  Successes:      $success_count
  Reverts:        $revert_count
  Revert rate:    ${revert_rate}%
  Duration:       ${TOTAL_DURATION:-0}s
  TPS:            $tps

Latency (success only):
  Average:        ${avg_latency}ms
  P50:            ${p50}ms
  P95:            ${p95}ms
  P99:            ${p99}ms

Files:
  Transaction log: $TX_LOG
  Anvil log:       $ANVIL_LOG
=============================================================================
EOSUMMARY

    cat "$SUMMARY"
}

# ---- Step 7: Verify on-chain state ----
verify_state() {
    echo "[7/7] Verifying on-chain state..."

    local total_supply
    total_supply=$(cast call "$TICKET_ADDRESS" "totalSupply()(uint256)" -r "$RPC_URL" 2>/dev/null || echo "unknown")
    echo "  Total supply: $total_supply"

    # Check a few seats
    for seat in 1 100 500; do
        local available
        available=$(cast call "$TICKET_ADDRESS" "isSeatAvailable(uint256)(bool)" "$seat" -r "$RPC_URL" 2>/dev/null || echo "unknown")
        echo "  Seat $seat available: $available"
    done
}

# ---- Main ----
main() {
    echo "============================================="
    echo "  Anvil Load Test"
    echo "  Users: $NUM_USERS | Parallel: $PARALLEL_JOBS"
    echo "============================================="
    echo ""

    check_deps
    start_anvil
    deploy_contracts
    generate_wallets
    fund_wallets
    execute_claims
    analyze_results
    verify_state

    echo ""
    echo "[*] Load test complete. Results in $RESULTS_DIR/"
}

main "$@"
