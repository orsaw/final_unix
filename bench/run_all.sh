#!/usr/bin/env bash
# benchmark: http/1.1 vs http/2 vs http/3 against https://bench.local
# base version: katya; h3 client, multiplexing and parsing fixes: uliana
set -e

H2LOAD="/opt/nghttp2-h3/bin/h2load"
BASE_URL="https://bench.local"
OUT_DIR="${OUT_DIR:-results}"
RAW_DIR="$OUT_DIR/raw"
CSV="$OUT_DIR/results.csv"
VER="$OUT_DIR/versions.txt"
RUNS="${RUNS:-5}"
SCENARIOS="${SCENARIOS:-S1 S2 S3 S4}"

mkdir -p "$RAW_DIR"

# 100 small files for W2
SMALL_URIS=""
for i in $(seq 0 99); do
    SMALL_URIS="$SMALL_URIS ${BASE_URL}/small/${i}.bin"
done

{
    echo "date=$(date -u +%Y-%m-%dT%H:%M:%SZ)"
    echo "os=$(lsb_release -ds)"
    echo "kernel=$(uname -r)"
    echo "openssl=$(openssl version)"
    echo "nginx=$(nginx -v 2>&1)"
    echo "h2load=$($H2LOAD --version 2>&1)"
    echo "runs_per_test=$RUNS"
    echo "W1: -c 1 -m 1 -n 5 /big.bin (10 MB)"
    echo "W2: h1 -c 6 -m 1, h2/h3 -c 1 -m 100; -n 100 over /small/0..99.bin (10 KB each)"
    echo "W3: -c 20 -m 1 -n 200 /small/0.bin"
    echo "S1 none, S2 netem delay 50ms, S3 netem loss 1%, S4 netem loss 5%, S5 netem delay 50ms loss 1% (on lo)"
} > "$VER"

echo "protocol,scenario,workload,run,connect_ms,ttfb_ms,total_ms,req_per_s,failed" > "$CSV"

set_netem() {
    tc qdisc del dev lo root 2>/dev/null || true
    case "$1" in
        S1) ;;
        S2) tc qdisc add dev lo root netem delay 50ms ;;
        S3) tc qdisc add dev lo root netem loss 1% ;;
        S4) tc qdisc add dev lo root netem loss 5% ;;
        S5) tc qdisc add dev lo root netem delay 50ms loss 1% ;;
    esac
}

trap 'tc qdisc del dev lo root 2>/dev/null || true' EXIT

proto_flag() {
    case "$1" in
        h1) echo "--h1" ;;
        h2) echo "--alpn-list=h2" ;;
        h3) echo "--h3" ;;
    esac
}

# turn one h2load output into one csv line (times in ms, median over clients)
parse() {
    awk -v p="$1" -v s="$2" -v w="$3" -v r="$4" '
    function ms(v) {
        gsub(/,/, "", v)
        if (v ~ /us$/) { sub(/us$/, "", v); return v / 1000 }
        if (v ~ /ms$/) { sub(/ms$/, "", v); return v + 0 }
        if (v ~ /s$/)  { sub(/s$/,  "", v); return v * 1000 }
        return ""
    }
    /^finished in/ { total = ms($3); rps = $4 }
    /^requests:/   { for (i = 1; i <= NF; i++) if ($i == "failed,") failed = $(i-1) }
    /^connect +:/  { conn = ms($5) }
    /^TTFB +:/     { ttfb = ms($5) }
    END { printf "%s,%s,%s,%s,%s,%s,%s,%s,%s\n", p, s, w, r, conn, ttfb, total, rps, failed }
    '
}

run_one() {
    local proto="$1" scenario="$2" workload="$3" r="$4"
    local flag args raw
    flag=$(proto_flag "$proto")
    raw="$RAW_DIR/${proto}_${scenario}_${workload}_${r}.txt"
    case "$workload" in
        W1) args="-c 1 -m 1 -n 5 ${BASE_URL}/big.bin" ;;
        W2) if [ "$proto" = "h1" ]; then
                args="-c 6 -m 1 -n 100 $SMALL_URIS"
            else
                args="-c 1 -m 100 -n 100 $SMALL_URIS"
            fi ;;
        W3) args="-c 20 -m 1 -n 200 ${BASE_URL}/small/0.bin" ;;
    esac
    timeout 300 $H2LOAD $flag $args > "$raw" 2>&1 || true
    parse "$proto" "$scenario" "$workload" "$r" < "$raw" >> "$CSV"
}

for scenario in $SCENARIOS; do
    set_netem "$scenario"
    echo "scenario $scenario"
    for r in $(seq 1 "$RUNS"); do
        for proto in h1 h2 h3; do
            for workload in W1 W2 W3; do
                run_one "$proto" "$scenario" "$workload" "$r"
            done
        done
    done
done

set_netem S1
echo "Done. Saved $CSV and $VER"
