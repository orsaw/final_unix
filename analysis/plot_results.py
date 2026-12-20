"""Recreate the report charts with Python and Matplotlib."""

import csv
from collections import defaultdict
from pathlib import Path
from statistics import median

import matplotlib

matplotlib.use("Agg")

from matplotlib import pyplot as plt
from matplotlib.ticker import FuncFormatter, LogLocator


ROOT = Path(__file__).resolve().parents[1]
OUT = ROOT / "analysis" / "figures"
PROTOCOLS = (
    ("h1", "HTTP/1.1", "#526074", "o", -0.22),
    ("h2", "HTTP/2", "#0066a1", "s", 0.0),
    ("h3", "HTTP/3", "#a94a19", "D", 0.22),
)
SCENARIOS = ("S1", "S2", "S3", "S4", "S5")


def read_runs():
    grouped = defaultdict(list)
    with (ROOT / "results" / "results.csv").open(newline="") as source:
        for row in csv.DictReader(source):
            grouped[row["workload"], row["scenario"], row["protocol"]].append(row)
    for workload in ("W1", "W2", "W3"):
        for scenario in SCENARIOS:
            for protocol, *_ in PROTOCOLS:
                runs = grouped[workload, scenario, protocol]
                if {row["run"] for row in runs} != set("12345") or len(runs) != 5:
                    raise ValueError(f"{workload}/{scenario}/{protocol} requires five runs")
                if any(int(row["failed"]) for row in runs):
                    raise ValueError(f"{workload}/{scenario}/{protocol} contains failed requests")
    return grouped


def save(fig, filename, handles):
    fig.legend(handles=handles, loc="upper center", ncols=3, frameon=False)
    fig.savefig(OUT / filename, dpi=270, bbox_inches="tight", pad_inches=0.1)
    plt.close(fig)


def plot_completion(runs):
    fig, axes = plt.subplots(1, 3, figsize=(9, 3.8), sharey=True)
    titles = ("W1  Large file", "W2  100 small files", "W3  20 clients")
    handles = []
    for axis, title, workload in zip(axes, titles, ("W1", "W2", "W3")):
        axis.set_title(title, fontsize=11, loc="left")
        axis.set_yscale("log")
        axis.set_ylim(4, 140000)
        axis.yaxis.set_major_locator(LogLocator(base=10))
        axis.yaxis.set_major_formatter(FuncFormatter(lambda value, _: f"{value:,.0f}"))
        axis.set_xticks(range(len(SCENARIOS)), SCENARIOS)
        for protocol, label, color, marker, offset in PROTOCOLS:
            x_positions = [x + offset for x in range(len(SCENARIOS))]
            medians = []
            for x, scenario in zip(x_positions, SCENARIOS):
                values = [float(row["total_ms"]) for row in runs[workload, scenario, protocol]]
                # Jitter along x so repeated values can still be counted.
                axis.scatter([x + j for j in (-0.05, -0.025, 0, 0.025, 0.05)],
                             values, color=color, alpha=0.40, s=12, linewidths=0)
                medians.append(median(values))
            handle = axis.scatter(x_positions, medians, color=color, marker=marker,
                                  s=47, label=label, edgecolors="white", linewidths=0.6,
                                  zorder=3)
            if axis is axes[0]:
                handles.append(handle)
    axes[0].set_ylabel("Batch completion (ms, log scale)")
    fig.subplots_adjust(top=0.79, wspace=0.16)
    save(fig, "batch-completion.png", handles)


def plot_startup(runs):
    fig, axes = plt.subplots(1, 2, figsize=(9, 2.85), sharey=True)
    handles = []
    for axis, scenario, title in zip(axes, ("S2", "S5"), ("S2  Delay", "S5  Delay and loss")):
        axis.set_title(title, fontsize=11, loc="left")
        axis.set_xticks([0, 1], ["Connect", "First byte"])
        axis.set_xlim(-0.49, 1.49)
        axis.set_ylim(0, 350)
        axis.set_yticks(range(0, 351, 70))
        for protocol, label, color, marker, offset in PROTOCOLS:
            values = [median(float(row[key]) for row in runs["W2", scenario, protocol])
                      for key in ("connect_ms", "ttfb_ms")]
            bars = axis.bar([offset, 1 + offset], values, width=0.2, color=color, label=label)
            axis.bar_label(bars, labels=[f"{value:.0f}" for value in values], fontsize=8,
                           padding=2, color=color)
            if axis is axes[0]:
                handles.append(bars)
    axes[0].set_ylabel("W2 elapsed time (ms)")
    fig.subplots_adjust(top=0.72, wspace=0.18)
    save(fig, "w2-startup.png", handles)


def main():
    plt.rcParams.update({
        "font.family": "DejaVu Sans",
        "font.size": 9,
        "axes.spines.top": False,
        "axes.spines.right": False,
        "axes.axisbelow": True,
        "axes.grid": True,
        "axes.grid.axis": "y",
        "grid.color": "#dfe5ec",
        "grid.linewidth": 0.65,
        "text.color": "#192638",
        "axes.labelcolor": "#192638",
        "axes.edgecolor": "#a7b3c2",
        "xtick.color": "#192638",
        "ytick.color": "#192638",
    })
    OUT.mkdir(exist_ok=True)
    runs = read_runs()
    plot_completion(runs)
    plot_startup(runs)


if __name__ == "__main__":
    main()
