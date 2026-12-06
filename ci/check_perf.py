import json
import os
import sys

report = json.load(open(sys.argv[1]))
mib = 1024 * 1024
first = float(report["firstLaunchSeconds"])
median = float(report["coldLaunchMedianSeconds"])
samples = report["launchSamples"]
print("launch first", first, "median", median, "samples", samples)
if len(samples) != 6 or first <= 0.05 or median <= 0.05 or any(sample <= 0.05 for sample in samples):
    raise SystemExit(f"launch samples are not real timings: {samples}")
final = int(report["finalRSS"])
base = int(report["afterTabsRSS"])
gap = float(report["maxMainThreadGapSeconds"])
print("rss final", round(final / mib, 1), "after tabs", round(base / mib, 1), "gap", gap)
if final >= 200 * mib:
    raise SystemExit(f"final RSS {final} is not under 200 MiB")
if final > base + 30 * mib:
    raise SystemExit(f"final RSS {final} is more than 30 MiB above the post-tabs {base}")
if gap <= 0 or gap >= 0.1:
    raise SystemExit(f"main-thread gap {gap} seconds is not under 100 ms")
stall = float(report["mainThreadStallDuringToolsMs"])
print("main thread stall during tools ms", stall)
tools = report["tools"]
slowest = report["slowest"]
if len(tools) < 90 or len(slowest) != 10:
    raise SystemExit(f"expected every tool time and 10 slowest, got {len(tools)} and {len(slowest)}")
ranked = sorted(tools, key=lambda row: (-float(row.get("stallMs", 0)), row.get("tool", "")))
lines = ["stallMs\tseconds\toutcome\ttool"]
for row in ranked:
    lines.append(
        f"{float(row.get('stallMs', 0)):.3f}\t{float(row.get('seconds', 0)):.3f}\t{row.get('outcome', '')}\t{row.get('tool', '')}"
    )
table = "\n".join(lines) + "\n"
out = os.path.join(os.path.dirname(os.path.abspath(sys.argv[1])), "stall-table.txt")
with open(out, "w", encoding="utf-8") as handle:
    handle.write(table)
print("per-tool stalls")
print(table, end="")
print("slowest")
for row in slowest:
    print(f"{row['seconds']:.3f} {row['tool']}")
if stall >= 100:
    raise SystemExit(f"main-thread stall during tools {stall} ms is not under 100 ms")
