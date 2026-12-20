# final_unix - http/1.1 vs http/2 vs http/3 on unix

final project for unix-based internet applications (innopolis), topic 11 - protocol comparison

one nginx server gives the same files over http/1.1, http/2 (tcp 443) and http/3 (quic, udp 443)
we test all three with one client (h2load with http/3) under 5 network conditions (tc netem on loopback) and 3 workloads

team
- Uliana Dobrynina - server, tls, unix setup, http/3 client build, final runs, traffic captures
- Ekaterina - test content, netem, benchmark script, medians
- Alexey Kuznetsov - protocol analysis, wireshark, graphs, report, slides

## whats in the repo

| path | what |
|---|---|
| `server/nginx/bench.conf` | nginx config - h1/h2 on tcp 443, h3 on udp 443, 80 redirects to 443, alt-svc, hsts, protocol in the access log |
| `server/tls/` | test ca and server cert, private keys are not here |
| `bench/make_content.sh` | makes test files - big.bin (10 MB), small/0..99.bin (10 KB each), index.html |
| `bench/run_all.sh` | runs all tests, writes `results/results.csv` |
| `bench/medians.py` | counts medians, writes `results/medians.md` |
| `results/` | csv, versions, medians, raw h2load output for every run |
| `analysis/capture.sh` | tcpdump captures + tls keys for wireshark |
| `analysis/captures/` | 5 captures - h1/h2/h3 clean, h2/h3 with delay + loss |
| `analysis/plot_results.py`, `analysis/figures/` | graphs |
| `report/` | report, environment info, screenshots |

## test machine

ubuntu 26.04 lts, kernel 7.0, openssl 3.5.5
nginx 1.28.3 from ubuntu apt - its already built with `--with-http_v3_module`
h2load from nghttp2 1.69.0, built from source with http/3
exact versions are in `report/environment.txt` and `results/versions.txt`

## 1. packages

```bash
sudo apt update
sudo apt install -y git nginx curl tcpdump build-essential pkg-config libssl-dev libev-dev libc-ares-dev zlib1g-dev libngtcp2-dev libngtcp2-crypto-ossl-dev libnghttp3-dev
git clone https://github.com/orsaw/final_unix.git
cd final_unix
nginx -V 2>&1 | tr ' ' '\n' | grep http_v3
```

the last command has to show `--with-http_v3_module`

## 2. tls - own test ca and server cert

```bash
cd server/tls
openssl req -x509 -newkey ec -pkeyopt ec_paramgen_curve:prime256v1 -nodes -keyout ca.key -out ca.crt -days 365 -subj "/CN=final_unix test CA"
openssl req -newkey ec -pkeyopt ec_paramgen_curve:prime256v1 -nodes -keyout bench.key -out bench.csr -subj "/CN=bench.local"
openssl x509 -req -in bench.csr -CA ca.crt -CAkey ca.key -CAcreateserial -out bench.crt -days 365 -extfile <(printf "subjectAltName=DNS:bench.local\nbasicConstraints=CA:FALSE\nextendedKeyUsage=serverAuth")
openssl verify -CAfile ca.crt bench.crt
cd ../..
echo "127.0.0.1 bench.local" | sudo tee -a /etc/hosts
sudo mkdir -p /etc/nginx/tls
sudo cp server/tls/bench.crt server/tls/bench.key /etc/nginx/tls/
sudo chown root:root /etc/nginx/tls/*
sudo chmod 600 /etc/nginx/tls/bench.key
sudo chmod 644 /etc/nginx/tls/bench.crt
sudo cp server/tls/ca.crt /usr/local/share/ca-certificates/final_unix_ca.crt
sudo update-ca-certificates
```

this makes a new ca on your machine
the certs in the repo are ours, our private keys never left our machine

## 3. nginx config and test files

```bash
sudo cp server/nginx/bench.conf /etc/nginx/sites-available/bench
sudo ln -sf /etc/nginx/sites-available/bench /etc/nginx/sites-enabled/bench
sudo rm -f /etc/nginx/sites-enabled/default
sudo bash bench/make_content.sh /var/www/bench
sudo nginx -t
sudo systemctl enable --now nginx
sudo systemctl reload nginx
sudo ss -lntup | grep nginx | awk '{print $1, $5}' | sort -u
```

you should see `tcp 0.0.0.0:443`, `tcp 0.0.0.0:80` and `udp 0.0.0.0:443`
if ufw is on - `sudo ufw allow 80/tcp`, `sudo ufw allow 443/tcp`, `sudo ufw allow 443/udp`

## 4. h2load with http/3

h2load and curl from apt dont have http/3, so we build nghttp2 1.69.0
it uses the system openssl 3.5 through `libngtcp2_crypto_ossl`, no custom tls library needed

```bash
mkdir -p ~/build && cd ~/build
wget https://github.com/nghttp2/nghttp2/releases/download/v1.69.0/nghttp2-1.69.0.tar.gz
tar xzf nghttp2-1.69.0.tar.gz && cd nghttp2-1.69.0
./configure --prefix=/opt/nghttp2-h3 --enable-app --enable-http3 --disable-shared --without-jemalloc --without-systemd
make -j"$(nproc)"
sudo make install
cd ~/final_unix
/opt/nghttp2-h3/bin/h2load --version
```

in the configure output check `libngtcp2_crypto_ossl: yes`, `libnghttp3: yes` and `HTTP/3 (EXPERIMENTAL): yes`
we install it into /opt/nghttp2-h3 so it doesnt touch the system h2load

## 5. quick check - all three protocols

```bash
curl -sI --http1.1 https://bench.local | head -1
curl -sI --http2 https://bench.local | grep -iE "^HTTP|alt-svc"
/opt/nghttp2-h3/bin/h2load --h3 -n 10 -c 1 https://bench.local/ | grep -E "Application protocol|succeeded"
sudo tail -3 /var/log/nginx/bench_access.log
```

you should get `HTTP/1.1 200`, `HTTP/2 200` with `alt-svc: h3=":443"`, `Application protocol: h3` with `10 succeeded`
and `proto=HTTP/3.0` in the log

## 6. benchmark

network scenarios - tc netem on `lo`
- S1 - nothing
- S2 - delay 50ms
- S3 - loss 1%
- S4 - loss 5%
- S5 - delay 50ms + loss 1%

netem on lo works both ways, so 50ms delay is about 100ms rtt

workloads
- W1 - one 10 MB file (`-c 1 -m 1 -n 5`)
- W2 - 100 files of 10 KB - h1 uses 6 connections like a browser (`-c 6 -m 1`), h2 and h3 use 1 connection with multiplexing (`-c 1 -m 100`)
- W3 - many clients (`-c 20 -m 1 -n 200`)

every test runs 5 times, we take the median

```bash
sudo SCENARIOS="S1 S2 S3 S4 S5" bash bench/run_all.sh
sudo chown -R $USER:$USER results
python3 bench/medians.py > results/medians.md
```

it takes about 30-40 min
the script needs root because of `tc`, it removes the netem rule when it ends
in our run S5 was added later, we ran it separately and added it to the same csv

## 7. traffic captures for wireshark

```bash
sudo bash analysis/capture.sh
sudo chown -R $USER:$USER analysis/captures
```

in wireshark - preferences -> protocols -> tls -> (pre)-master-secret log filename -> the matching `<name>_keys.txt`
same file works for tls over tcp and for quic
the keys are only from test sessions with a test cert

## 8. failure check - udp 443 blocked

ufw lets all loopback traffic through by default, so for a local test we drop udp 443 with iptables

```bash
sudo iptables -I INPUT -p udp --dport 443 -j DROP
timeout 15 /opt/nghttp2-h3/bin/h2load --h3 -n 1 -c 1 https://bench.local/ | grep -E "succeeded|errored"
curl -sI --http2 https://bench.local | head -1
sudo iptables -D INPUT -p udp --dport 443 -j DROP
```

http/3 fails - quic cant connect, h2load just hangs until timeout kills it (you see "Terminated")
http/2 over tcp still works
a browser in this case just stays on http/2

## results and limits

medians are in `results/medians.md`, analysis and graphs are in the report

main points
- without network problems http/2 is about 2x faster than http/1.1 on 100 small files, thats multiplexing
- http/1.1 suffers the most from packet loss
- in our setup http/3 was slower than http/2 even with delay + loss
- most likely its the implementation and nginx defaults (`http3_stream_buffer_size 64k`), not the protocol itself

everything runs on one machine over loopback, netem is not a real network
