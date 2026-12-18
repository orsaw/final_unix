#!/usr/bin/env bash
# capture h1/h2/h3 traffic + tls keys for wireshark (uliana)
set -e
H2LOAD=/opt/nghttp2-h3/bin/h2load
OUT=analysis/captures
mkdir -p "$OUT"

URIS=""
for i in $(seq 0 99); do URIS="$URIS https://bench.local/small/${i}.bin"; done

capture() {
    local name="$1"; shift
    tcpdump -i lo -U -w "$OUT/${name}.pcap" port 443 2>/dev/null &
    local pid=$!
    sleep 1
    SSLKEYLOGFILE="$OUT/${name}_keys.txt" "$@" > "$OUT/${name}_h2load.txt" 2>&1 || true
    sleep 1
    kill $pid
    wait $pid 2>/dev/null || true
    echo "done: $name"
}

tc qdisc del dev lo root 2>/dev/null || true
trap 'tc qdisc del dev lo root 2>/dev/null || true' EXIT

capture h1_clean $H2LOAD --h1 -c 6 -m 1 -n 100 $URIS
capture h2_clean $H2LOAD --alpn-list=h2 -c 1 -m 100 -n 100 $URIS
capture h3_clean $H2LOAD --h3 -c 1 -m 100 -n 100 $URIS

tc qdisc add dev lo root netem delay 50ms loss 1%
capture h2_loss $H2LOAD --alpn-list=h2 -c 1 -m 100 -n 100 $URIS
capture h3_loss $H2LOAD --h3 -c 1 -m 100 -n 100 $URIS
