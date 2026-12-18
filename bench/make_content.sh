#!/usr/bin/env bash
set -e

DIR="${1:-./content}"
mkdir -p "$DIR/small"

head -c 10485760 /dev/urandom > "$DIR/big.bin"

for i in $(seq 0 99); do
    head -c 10240 /dev/urandom > "$DIR/small/${i}.bin"
done

{
    echo "<html><body>"
    for i in $(seq 0 99); do
        echo "<a href=\"/small/${i}.bin\">${i}</a>"
    done
    echo "</body></html>"
} > "$DIR/index.html"
