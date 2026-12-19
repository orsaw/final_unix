import csv
import statistics
from collections import defaultdict

rows = defaultdict(list)
with open("results/results.csv", newline="") as f:
    for r in csv.DictReader(f):
        key = (r["scenario"], r["workload"], r["protocol"])
        rows[key].append(r)

def med(vals):
    nums = [float(v) for v in vals if v not in ("", None)]
    return f"{statistics.median(nums):.2f}" if nums else "-"

print("| Scenario | Workload | Protocol | total_ms | ttfb_ms | connect_ms | req_per_s |")
print("|---|---|---|---|---|---|---|")
for s, w, p in sorted(rows):
    grp = rows[(s, w, p)]
    print(
        f"| {s} | {w} | {p} "
        f"| {med(x['total_ms'] for x in grp)} "
        f"| {med(x['ttfb_ms'] for x in grp)} "
        f"| {med(x['connect_ms'] for x in grp)} "
        f"| {med(x['req_per_s'] for x in grp)} |"
    )
