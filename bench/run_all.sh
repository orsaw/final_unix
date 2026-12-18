#!/usr/bin/env bash
set -e

BASE_URL="https://bench.local"
OUT_DIR="results"
CSV="$OUT_DIR/results.csv"
VER="$OUT_DIR/versions.txt"
RUNS=5

mkdir -p "$OUT_DIR"

{
    echo "date=$(date -u +%Y-%m-%dT%H:%M:%SZ)"
    echo "kernel=$(uname -r)"
    echo "openssl=$(openssl version)"
    echo "h2load=$(h2load --version 2>&1 || true)"
    echo "curl=$(curl --version 2>&1 | head -n 1 || true)"
    echo "h3_client=MISSING"
} > "$VER"

echo "protocol,scenario,workload,run,connect_ms,ttfb_ms,total_ms,req_per_s,failed" > "$CSV"

set_netem() {
    sudo tc qdisc del dev lo root 2>/dev/null || true
    case "$1" in
        S1) ;;
        S2) sudo tc qdisc add dev lo root netem delay 50ms ;;
        S3) sudo tc qdisc add dev lo root netem loss 1% ;;
        S4) sudo tc qdisc add dev lo root netem loss 5% ;;
    esac
}

trap 'sudo tc qdisc del dev lo root 2>/dev/null || true' EXIT

run_h2load() {
    local proto="$1" scenario="$2" workload="$3" path="$4" clients="$5" reqs="$6"
    local alpn_flag=""
    [ "$proto" = "h1" ] && alpn_flag="--h1"

    for r in $(seq 1 "$RUNS"); do
        out=$(h2load $alpn_flag -c "$clients" -n "$reqs" "${BASE_URL}${path}" 2>&1 || true)
        rps=$(echo "$out" | awk '/req\/s/ {print $1; exit}')
        failed=$(echo "$out" | awk -F'[(), ]+' '/requests:/ {for(i=1;i<=NF;i++) if($i=="failed") print $(i+1); exit}')
        echo "${proto},${scenario},${workload},${r},,,,${rps},${failed}" >> "$CSV"
    done
}

for scenario in S1 S2 S3 S4; do
    set_netem "$scenario"

    for proto in h1 h2; do
        run_h2load "$proto" "$scenario" "W1" "/big.bin" 1 5
        run_h2load "$proto" "$scenario" "W2" "/index.html" 1 5
        run_h2load "$proto" "$scenario" "W3" "/small/0.bin" 10 50
    done

    for r in $(seq 1 "$RUNS"); do
        echo "h3,${scenario},W1,${r},,,,," >> "$CSV"
        echo "h3,${scenario},W2,${r},,,,," >> "$CSV"
        echo "h3,${scenario},W3,${r},,,,," >> "$CSV"
    done
done

set_netem S1
echo "Done. Saved $CSV and $VER"

