"""Bounded scale and timing measurements for MoonStump via Node CLI."""
import argparse
from datetime import datetime, timezone
import json
import math
from pathlib import Path
import statistics
import subprocess
import tempfile
import time

from common import ROOT, evidence_base, run


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("--sizes", default="256,1024,4096")
    parser.add_argument("--window", type=int, default=32)
    parser.add_argument("--repeats", type=int, default=3)
    args = parser.parse_args()

    sizes = [int(x) for x in args.sizes.split(",") if x.strip()]
    run(["moon", "build", "--target", "js", "--deny-warn"], target="js")

    base = ROOT / "artifacts"
    base.mkdir(exist_ok=True)
    work = Path(tempfile.mkdtemp(prefix="bench-", dir=base)).resolve()
    rows = []

    for n in sizes:
        series = [math.sin(0.2 * i) + 0.3 * math.cos(0.05 * i) for i in range(n)]
        job = {"format": "moonstump/1", "mode": "stump", "window_size": args.window, "top_k_motifs": 2, "top_k_discords": 2, "series": series}
        in_file = work / f"in-{n}.json"
        in_file.write_text(json.dumps(job), encoding="utf-8")
        elapsed = []
        last_resp = None
        for _ in range(args.repeats):
            t0 = time.perf_counter()
            proc = subprocess.run(
                ["node", str(ROOT / "tools/moonstump.mjs"), str(in_file)],
                cwd=ROOT,
                check=True,
                capture_output=True,
                text=True,
                encoding="utf-8",
            )
            elapsed.append(time.perf_counter() - t0)
            last_resp = json.loads(proc.stdout)
        assert last_resp and last_resp["ok"] is True
        rows.append(
            dict(
                series_length=n,
                window_size=args.window,
                evaluated_pairs=int(last_resp["evaluated_pairs"]),
                median_seconds=round(statistics.median(elapsed), 4),
                min_seconds=round(min(elapsed), 4),
                max_seconds=round(max(elapsed), 4),
            )
        )

    report = dict(
        evidence_base("js", [["python", "tools/benchmark.py", "--sizes", args.sizes, "--repeats", str(args.repeats)]]),
        status="passed",
        timestamp_utc=datetime.now(timezone.utc).isoformat(),
        measurements=rows,
    )
    (base / "benchmark.json").write_text(json.dumps(report, indent=2) + "\n", encoding="utf-8")
    print("Scale benchmark:", json.dumps(rows))


if __name__ == "__main__":
    main()
