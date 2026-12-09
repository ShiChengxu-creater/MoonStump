"""Bounded scale, timing, and OS peak memory measurements for MoonStump via Node CLI."""
import argparse
import ctypes
from datetime import datetime, timezone
from hashlib import sha256
import json
import math
import os
from pathlib import Path
import statistics
import subprocess
import tempfile
import time

from common import ROOT, evidence_base, run


class _PROCESS_MEMORY_COUNTERS(ctypes.Structure):
    _fields_ = [
        ("cb", ctypes.c_ulong),
        ("PageFaultCount", ctypes.c_ulong),
        ("PeakWorkingSetSize", ctypes.c_size_t),
        ("WorkingSetSize", ctypes.c_size_t),
        ("QuotaPeakPagedPoolUsage", ctypes.c_size_t),
        ("QuotaPagedPoolUsage", ctypes.c_size_t),
        ("QuotaPeakNonPagedPoolUsage", ctypes.c_size_t),
        ("QuotaNonPagedPoolUsage", ctypes.c_size_t),
        ("PagefileUsage", ctypes.c_size_t),
        ("PeakPagefileUsage", ctypes.c_size_t),
    ]


def _sample_peak_rss_mib(pid: int) -> float:
    if os.name == "nt":
        PROCESS_QUERY_LIMITED_INFORMATION = 0x1000
        PROCESS_VM_READ = 0x0010
        handle = ctypes.windll.kernel32.OpenProcess(
            PROCESS_QUERY_LIMITED_INFORMATION | PROCESS_VM_READ, False, pid
        )
        if not handle:
            return 0.0
        try:
            counters = _PROCESS_MEMORY_COUNTERS()
            counters.cb = ctypes.sizeof(counters)
            ok = ctypes.windll.psapi.GetProcessMemoryInfo(
                handle, ctypes.byref(counters), counters.cb
            )
            if ok:
                return counters.PeakWorkingSetSize / (1024.0 * 1024.0)
            return 0.0
        finally:
            ctypes.windll.kernel32.CloseHandle(handle)
    status_path = Path(f"/proc/{pid}/status")
    if status_path.is_file():
        try:
            for line in status_path.read_text("utf-8", errors="ignore").splitlines():
                if line.startswith("VmHWM:"):
                    parts = line.split()
                    if len(parts) >= 2:
                        return int(parts[1]) / 1024.0
        except OSError:
            return 0.0
    return 0.0


def run_measured_cli(adapter: Path, in_file: Path, cwd: Path) -> tuple[float, float, str]:
    with (
        tempfile.TemporaryFile(mode="w+", encoding="utf-8") as out_f,
        tempfile.TemporaryFile(mode="w+", encoding="utf-8") as err_f,
    ):
        t0 = time.perf_counter()
        proc = subprocess.Popen(
            ["node", str(adapter), str(in_file)],
            cwd=cwd,
            stdout=out_f,
            stderr=err_f,
        )
        peak_mib = 0.0
        while proc.poll() is None:
            peak_mib = max(peak_mib, _sample_peak_rss_mib(proc.pid))
            time.sleep(0.01)
        peak_mib = max(peak_mib, _sample_peak_rss_mib(proc.pid))
        proc.wait()
        elapsed = time.perf_counter() - t0
        out_f.seek(0)
        err_f.seek(0)
        stdout = out_f.read()
        stderr = err_f.read()
        if proc.returncode != 0:
            raise RuntimeError(f"CLI failed ({proc.returncode}): {stderr}\n{stdout}")
        return elapsed, peak_mib, stdout


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("--sizes", default="256,1024,4096")
    parser.add_argument("--window", type=int, default=32)
    parser.add_argument("--repeats", type=int, default=3)
    parser.add_argument("--include-stream", action="store_true")
    args = parser.parse_args()

    sizes = [int(x) for x in args.sizes.split(",") if x.strip()]
    run(["moon", "build", "--target", "js", "--deny-warn"], target="js")

    base = ROOT / "artifacts"
    base.mkdir(exist_ok=True)
    work = Path(tempfile.mkdtemp(prefix="bench-", dir=base)).resolve()
    adapter = ROOT / "tools" / "moonstump.mjs"
    rows = []

    for n in sizes:
        series = [math.sin(0.2 * i) + 0.3 * math.cos(0.05 * i) for i in range(n)]
        job = {
            "format": "moonstump/1",
            "mode": "stump",
            "window_size": args.window,
            "top_k_motifs": 2,
            "top_k_discords": 2,
            "series": series,
        }
        in_file = work / f"in-{n}.json"
        in_file.write_text(json.dumps(job), encoding="utf-8")
        elapsed, peaks, hashes = [], [], set()
        last_resp = None
        for _ in range(args.repeats):
            dt, pk, out = run_measured_cli(adapter, in_file, ROOT)
            elapsed.append(dt)
            peaks.append(pk)
            hashes.add(sha256(out.encode("utf-8")).hexdigest())
            last_resp = json.loads(out)
        assert last_resp and last_resp["ok"] is True
        assert len(hashes) == 1, "Non-deterministic output across repeats"
        rows.append(
            dict(
                workload=f"stump_{n}",
                series_length=n,
                window_size=args.window,
                evaluated_pairs=int(last_resp["evaluated_pairs"]),
                median_seconds=round(statistics.median(elapsed), 4),
                min_seconds=round(min(elapsed), 4),
                max_seconds=round(max(elapsed), 4),
                peak_rss_mib=round(max(peaks), 2),
                output_sha256=next(iter(hashes)),
            )
        )

    if args.include_stream:
        stream_series = [math.sin(0.15 * i) + 0.25 * math.cos(0.07 * i) for i in range(600)]
        s_job = {
            "format": "moonstump/1",
            "mode": "stumpi",
            "window_size": 24,
            "egress": True,
            "series": stream_series[:200],
            "stream": stream_series[200:],
        }
        s_file = work / "stream-egress-400.json"
        s_file.write_text(json.dumps(s_job), encoding="utf-8")
        elapsed, peaks, hashes = [], [], set()
        for _ in range(args.repeats):
            dt, pk, out = run_measured_cli(adapter, s_file, ROOT)
            elapsed.append(dt)
            peaks.append(pk)
            hashes.add(sha256(out.encode("utf-8")).hexdigest())
            assert json.loads(out)["ok"] is True
        assert len(hashes) == 1
        rows.append(
            dict(
                workload="stumpi_egress_200w_400s",
                series_length=600,
                window_size=24,
                evaluated_pairs=400 * (200 - 24),
                median_seconds=round(statistics.median(elapsed), 4),
                min_seconds=round(min(elapsed), 4),
                max_seconds=round(max(elapsed), 4),
                peak_rss_mib=round(max(peaks), 2),
                output_sha256=next(iter(hashes)),
            )
        )

    report = dict(
        evidence_base(
            "js",
            [["python", "tools/benchmark.py", "--sizes", args.sizes, "--repeats", str(args.repeats)]],
        ),
        status="passed",
        timestamp_utc=datetime.now(timezone.utc).isoformat(),
        memory_note="Sampled OS process PeakWorkingSetSize (Windows) / VmHWM (Linux) every 10ms; includes Node.js runtime",
        measurements=rows,
    )
    (base / "benchmark.json").write_text(json.dumps(report, indent=2) + "\n", encoding="utf-8")
    print("Scale benchmark:", json.dumps(rows))


if __name__ == "__main__":
    main()
