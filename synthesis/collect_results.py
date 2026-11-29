"""Reads the runs of run_synth.py --matrix and writes two CSV files.

    python3 collect_results.py [--top RS5] [--matrix-dir matrix] [--depth 3]

matrix/summary.csv has one row per run: the configuration, LLEN, total area
(um2), cell count, the worst setup slack of the slow corner (ps), and the
start and end points of that path. matrix/instances.csv has the area of each
hierarchical instance down to --depth, one row per run and instance.
"""
import argparse
import csv
import os
import re

VIEW = "analysis_view_0p81v_125c_capwst_slowest"
ROW = re.compile(r"^(\s*)(\S+)\s+(\S+)\s+(\d+)\s+([\d.]+)\s+([\d.]+)\s+([\d.]+)\s*$")
RUN = re.compile(r"^(?P<config>.+)_llen(?P<llen>\d+)$")


def areas(path):
    """[(instance path, depth, cell count, total area)] from report_area."""
    rows, stack, started = [], [], False
    with open(path) as report:
        for line in report:
            if line.startswith("-----"):
                started = True
                continue
            match = ROW.match(line.rstrip("\n")) if started else None
            if not match:
                continue
            depth = len(match.group(1)) // 2
            stack[depth:] = [match.group(2)]
            instance = "/".join(stack[1:]) or "(top)"
            rows.append((instance, depth, int(match.group(4)), float(match.group(7))))
    return rows


def worst_path(path):
    """(slack, startpoint, endpoint) of the first path of report_timing."""
    with open(path) as report:
        text = report.read()
    slack = re.search(r"Slack:=\s+(-?\d+)", text)
    start = re.search(r"Startpoint: \(\w\) (\S+)", text)
    end = re.search(r"Endpoint: \(\w\) (\S+)", text)
    if not (slack and start and end):
        return "", "", ""
    return int(slack.group(1)), start.group(1), end.group(1)


def main():
    here = os.path.dirname(os.path.abspath(__file__))
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("--top", default="RS5", help="top module of the runs (default: RS5)")
    parser.add_argument("--matrix-dir", default=os.path.join(here, "matrix"), help="folder of the runs (default: matrix)")
    parser.add_argument("--depth", type=int, default=3, help="deepest instance level in instances.csv (default: 3)")
    args = parser.parse_args()

    summary, instances = [], []
    for run in sorted(os.listdir(args.matrix_dir)):
        match = RUN.match(run)
        reports = os.path.join(args.matrix_dir, run, "results", "reports")
        area_report = os.path.join(reports, f"{args.top}_area.rpt")
        timing_report = os.path.join(reports, f"{args.top}_timing_setup_{VIEW}.rpt")
        if not match or not os.path.isfile(area_report):
            continue
        config, llen = match.group("config"), int(match.group("llen"))
        rows = areas(area_report)
        _, _, cells, total = rows[0]
        slack, start, end = worst_path(timing_report) if os.path.isfile(timing_report) else ("", "", "")
        summary.append([config, llen, f"{total:.1f}", cells, slack, start, end])
        for instance, depth, count, area in rows:
            if depth <= args.depth:
                instances.append([config, llen, instance, count, f"{area:.1f}"])

    with open(os.path.join(args.matrix_dir, "summary.csv"), "w", newline="") as out:
        writer = csv.writer(out)
        writer.writerow(["config", "llen", "area_um2", "cells", "slack_ps", "startpoint", "endpoint"])
        writer.writerows(summary)
    with open(os.path.join(args.matrix_dir, "instances.csv"), "w", newline="") as out:
        writer = csv.writer(out)
        writer.writerow(["config", "llen", "instance", "cells", "area_um2"])
        writer.writerows(instances)
    print(f"{len(summary)} runs in {args.matrix_dir}")


if __name__ == "__main__":
    main()
