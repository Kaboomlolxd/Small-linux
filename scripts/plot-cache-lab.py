#!/usr/bin/env python3
"""Plot the median dependent load timings from a cache lab serial log."""
import argparse
from pathlib import Path

import matplotlib

matplotlib.use("Agg")
import matplotlib.pyplot as plt
from matplotlib.ticker import ScalarFormatter


SERIES = {
    ("random", "base", "off"): ("Random · 4 KiB pages", "#185b9b", "-"),
    ("random", "thp-requested", "off"): ("Random · THP requested", "#b8411b", "-"),
    ("linear", "base", "off"): ("Sequential · 4 KiB pages", "#237a50", "-"),
    ("random", "base", "on"): ("Random · locked RAM", "#625184", "--"),
}


def read_sweeps(path):
    completed = {}
    mode, rows = None, []
    for line in path.read_text(errors="replace").splitlines():
        if line.startswith("CACHELAB cpu="):
            settings = dict(field.split("=", 1) for field in line.split()[1:])
            mode = (settings["order"], settings["pages"], settings["lock"])
            rows = []
        elif line == "CACHELAB DONE":
            if mode in SERIES and rows:
                completed[mode] = sorted(rows)
            mode = None
        elif mode in SERIES:
            fields = line.split("\t")
            if len(fields) == 6 and fields[0].isdigit():
                rows.append((int(fields[0]), float(fields[1])))
    return completed


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("log", type=Path)
    parser.add_argument("output", type=Path)
    args = parser.parse_args()
    sweeps = read_sweeps(args.log)
    if not sweeps:
        parser.error("the log contains no completed sweeps")
    fig, ax = plt.subplots(figsize=(8.5, 4.7), layout="constrained")
    for mode, (label, color, style) in SERIES.items():
        if mode in sweeps:
            sizes, medians = zip(*sweeps[mode])
            ax.plot(sizes, medians, style, color=color, marker="o", markersize=3, label=label)
    ax.set_xscale("log", base=2)
    ax.set_yscale("log", base=2)
    ax.set_xticks([4, 16, 64, 256, 1024, 4096, 16384, 32768])
    ax.xaxis.set_major_formatter(ScalarFormatter())
    ax.yaxis.set_major_formatter(ScalarFormatter())
    ax.set(title="Cache lab · dependent load latency", xlabel="Working set (KiB)",
           ylabel="Median nanoseconds per load")
    ax.grid(alpha=0.25)
    ax.legend(frameon=False, loc="upper left")
    fig.savefig(args.output, dpi=140)


if __name__ == "__main__":
    main()
