"""Paired performance and byte-level output comparison against an immutable baseline Git ref."""
import argparse
from datetime import datetime, timezone
from hashlib import sha256
from io import BytesIO
import json
import math
from pathlib import Path
import statistics
import subprocess
import tempfile
import zipfile

from benchmark import run_measured_cli
from common import ROOT, evidence_base, run


def extract_ref(ref: str, dest: Path) -> None:
    raw = subprocess.run(
        ["git", "archive", "--format=zip", ref],
        cwd=ROOT,
        check=True,
        capture_output=True,
    ).stdout
    with zipfile.ZipFile(BytesIO(raw)) as zf:
        zf.extractall(dest)


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("--baseline", default="64d48c7")
    parser.add_argument("--repeats", type=int, default=3)
    parser.add_argument("--smoke", action="store_true")
    args = parser.parse_args()

    run(["moon", "build", "--target", "js", "--deny-warn"], target="js")
    base = ROOT / "artifacts"
    base.mkdir(exist_ok=True)
    work = Path(tempfile.mkdtemp(prefix="perf-compare-", dir=base)).resolve()
    old_dir = work / "baseline"
    old_dir.mkdir()
    extract_ref(args.baseline, old_dir)
    # Historical baseline (e.g. 64d48c7 from moonc 0.10.14) may emit deprecation warnings on moonc 1.0.0-rc3+
    run(["moon", "build", "--target", "js"], cwd=old_dir, target="js")

    fix = ROOT / "fixtures" / "real"
    co2 = json.loads((fix / "co2_weekly.json").read_text("utf-8"))["values"]
    eln = json.loads((fix / "elnino_sst.json").read_text("utf-8"))["values"]

    workloads = [
        (
            "co2_self_join",
            {"format": "moonstump/1", "mode": "stump", "window_size": 52, "top_k_motifs": 2, "top_k_discords": 3, "series": co2},
        ),
        (
            "elnino_stumpi_egress",
            {"format": "moonstump/1", "mode": "stumpi", "window_size": 12, "egress": True, "series": eln[:120], "stream": eln[120:360]},
        ),
    ]
    if not args.smoke:
        synth_4096 = [math.sin(0.2 * i) + 0.3 * math.cos(0.05 * i) for i in range(4096)]
        synth_stream = [math.sin(0.15 * i) + 0.25 * math.cos(0.07 * i) for i in range(1000)]
        workloads.extend(
            [
                (
                    "batch_4096_m32",
                    {"format": "moonstump/1", "mode": "stump", "window_size": 32, "series": synth_4096},
                ),
                (
                    "stumpi_egress_250w_750s",
                    {"format": "moonstump/1", "mode": "stumpi", "window_size": 24, "egress": True, "series": synth_stream[:250], "stream": synth_stream[250:]},
                ),
            ]
        )

    old_adapter = old_dir / "tools" / "moonstump.mjs"
    new_adapter = ROOT / "tools" / "moonstump.mjs"
    rows = []

    for name, payload in workloads:
        in_file = work / f"{name}.json"
        in_file.write_text(json.dumps(payload), encoding="utf-8")
        # Warmup once on each build
        _, _, w_old = run_measured_cli(old_adapter, in_file, old_dir)
        _, _, w_new = run_measured_cli(new_adapter, in_file, ROOT)
        old_j = json.loads(w_old)
        new_j = json.loads(w_new)
        assert old_j["ok"] and new_j["ok"]

        old_times, new_times = [], []
        old_peaks, new_peaks = [], []
        old_hash = sha256(w_old.encode("utf-8")).hexdigest()
        new_hash = sha256(w_new.encode("utf-8")).hexdigest()
        for _ in range(args.repeats):
            t1, p1, o1 = run_measured_cli(old_adapter, in_file, old_dir)
            t2, p2, o2 = run_measured_cli(new_adapter, in_file, ROOT)
            assert sha256(o1.encode("utf-8")).hexdigest() == old_hash
            assert sha256(o2.encode("utf-8")).hexdigest() == new_hash
            old_times.append(t1)
            new_times.append(t2)
            old_peaks.append(p1)
            new_peaks.append(p2)

        # Verify numerical equivalence (<= 1e-11 max distance diff even when TwoSum improves ULP)
        prof_old = old_j.get("profile") or old_j["snapshot"]["profile"]
        prof_new = new_j.get("profile") or new_j["snapshot"]["profile"]
        max_diff = 0.0
        for a, b in zip(prof_old, prof_new):
            if a is None or b is None:
                assert a is None and b is None
            else:
                max_diff = max(max_diff, abs(float(a) - float(b)))
        assert max_diff <= 1.0e-11, (name, max_diff)

        rows.append(
            dict(
                workload=name,
                baseline_median_s=round(statistics.median(old_times), 4),
                current_median_s=round(statistics.median(new_times), 4),
                baseline_peak_mib=round(max(old_peaks), 2),
                current_peak_mib=round(max(new_peaks), 2),
                byte_identical=old_hash == new_hash,
                max_profile_diff=max_diff,
            )
        )

    report = dict(
        evidence_base("js", [["python", "tools/compare_performance.py", "--baseline", args.baseline, "--repeats", str(args.repeats)]]),
        status="passed",
        baseline_ref=args.baseline,
        timestamp_utc=datetime.now(timezone.utc).isoformat(),
        comparisons=rows,
    )
    (base / "performance-comparison.json").write_text(json.dumps(report, indent=2) + "\n", encoding="utf-8")
    print("Paired performance comparison:", json.dumps(rows, indent=2))


if __name__ == "__main__":
    main()
