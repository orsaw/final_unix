# W2 packet analysis and benchmark figures

Alexey Kuznetsov inspected the five W2 captures collected by Uliana and plotted the benchmark results from `results/results.csv`. The captures are individual W2 runs. The charts summarize the five benchmark repeats in each test cell.

## Rebuild the charts

From the repository root, with Python 3 and Matplotlib installed:

```bash
python3 analysis/plot_results.py
```

The script writes `figures/batch-completion.png` and `figures/w2-startup.png` within `analysis/`. The first chart shows individual measurements and medians on a logarithmic scale. The second compares median W2 connect and first-byte times for S2 and S5.

## Inspect the captures in Wireshark

Open each PCAP from `analysis/captures/`. In **Preferences → Protocols → TLS**, set **(Pre)-Master-Secret log filename** to the matching `*_keys.txt` file. The same preference provides the test session keys for HTTP/2 and QUIC. The figures use Wireshark 4.4.7.

| Capture | Display filter | Frames and findings |
| --- | --- | --- |
| `h1_clean` | `tcp.flags.syn == 1 && tcp.flags.ack == 0` | Frames 1, 4, 7, 10, 13 and 16 open six TCP connections. `http.request.method == "GET"` and the `http.request.uri` field show 100 requests covering 17 distinct paths. |
| `h2_clean` | `http2 && frame.number >= 12 && frame.number <= 24` | TCP stream 0 carries many HTTP/2 streams. Frame 12 starts the requests, 13 carries the first response headers and 14 carries response data. Frames 1–8 show the TCP and TLS setup. |
| `h3_clean` | `frame.number <= 5 && (quic.long.packet_type \|\| http3)` | The server's Initial and Handshake share frame 2. The client sends request data in frame 3. The first response headers are in frame 5 and the first response body data appears in frame 14. Use `udp.srcport == 443 && http3.headers.status == 200` to inspect responses across streams on one QUIC connection. |
| `h2_loss` | `tcp.analysis.retransmission` | No matches in this capture. `tcp.analysis.zero_window \|\| tcp.analysis.window_update` shows receive-window pauses at 50, 61, 69 and 79 and their reopening at 51, 62, 70 and 80. |
| `h3_loss` | `(udp.srcport == 443 && quic.header_form == 0 && frame.number >= 7 && frame.number <= 11) \|\| frame.number == 21` | The server's packet numbers jump from 2 to 4. The client ACK in frame 21 leaves packet 3 unacknowledged. Use `frame.number == 88` and expand the STREAM frames to see packet 55 carry 1,168 bytes starting at offset 2,930 in stream 0. |

HTTP/2 multiplexing shares the ordered TCP byte stream. In this particular loss capture, the observable TCP pauses came from zero receive windows. In the QUIC loss capture, the ACK gaps and stream offsets show server-side recovery even though the h2load counter for client-side sending reports zero lost packets.
