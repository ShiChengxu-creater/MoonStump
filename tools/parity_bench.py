"""Cross-backend (native, js, wasm-gc) release parity and wall-time/RSS comparison."""
import argparse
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

from benchmark import _sample_peak_rss_mib
from common import ROOT, build_environment, evidence_base, run


def _release_command(target: str, payload_text: str) -> list[str]:
    if target == "native":
        base = ROOT / "_build" / "native" / "release" / "build" / "cmd" / "moonstump"
        for name in ("moonstump.exe", "moonstump"):
            cand = base / name
            if cand.is_file():
                return [str(cand), payload_text]
        raise FileNotFoundError(f"Compiled native executable not found under {base}")
    if target == "js":
        return ["node", str(ROOT / "_build" / "js" / "release" / "build" / "cmd" / "moonstump" / "moonstump.js"), payload_text]
    if target == "wasm-gc":
        return ["moonrun", str(ROOT / "_build" / "wasm-gc" / "release" / "build" / "cmd" / "moonstump" / "moonstump.wasm"), payload_text]
    raise ValueError(f"Unsupported target: {target}")


def _scale_bench_command(target: str, n: int, m: int) -> list[str]:
    if target == "native":
        base = ROOT / "_build" / "native" / "release" / "build" / "examples" / "scale_bench"
        for name in ("scale_bench.exe", "scale_bench"):
            cand = base / name
            if cand.is_file():
                return [str(cand), str(n), str(m)]
        raise FileNotFoundError(f"Compiled native scale_bench not found under {base}")
    if target == "js":
        return [
            "node",
            str(ROOT / "_build" / "js" / "release" / "build" / "examples" / "scale_bench" / "scale_bench.js"),
            str(n),
            str(m),
        ]
    if target == "wasm-gc":
        return [
            "moonrun",
            str(ROOT / "_build" / "wasm-gc" / "release" / "build" / "examples" / "scale_bench" / "scale_bench.wasm"),
            str(n),
            str(m),
        ]
    raise ValueError(f"Unsupported target: {target}")


def _run_measured(cmd: list[str], target: str) -> tuple[float, float, str]:
    env = build_environment(target)
    with (
        tempfile.TemporaryFile(mode="w+", encoding="utf-8") as out_f,
        tempfile.TemporaryFile(mode="w+", encoding="utf-8") as err_f,
    ):
        t0 = time.perf_counter()
        proc = subprocess.Popen(cmd, cwd=ROOT, env=env, stdout=out_f, stderr=err_f)
        peak_mib = 0.0
        while proc.poll() is None:
            peak_mib = max(peak_mib, _sample_peak_rss_mib(proc.pid))
            time.sleep(0.005)
        peak_mib = max(peak_mib, _sample_peak_rss_mib(proc.pid))
        proc.wait()
        elapsed = time.perf_counter() - t0
        out_f.seek(0)
        err_f.seek(0)
        stdout = out_f.read()
        stderr = err_f.read()
        if proc.returncode != 0:
            raise RuntimeError(f"{target} command failed ({proc.returncode}): {stderr}\n{stdout}")
        return elapsed, peak_mib, stdout.strip()


def _compare_numeric_lists(a: list, b: list) -> float:
    assert len(a) == len(b), (len(a), len(b))
    max_d = 0.0
    for x, y in zip(a, b):
        if x is None or y is None:
            assert x is None and y is None, (x, y)
        else:
            max_d = max(max_d, abs(float(x) - float(y)))
    return max_d


def _compare_outputs(ref: dict, cand: dict, name: str) -> float:
    assert ref["ok"] is True and cand["ok"] is True
    assert ref["mode"] == cand["mode"]
    mode = ref["mode"]
    if mode == "stump":
        assert ref["index"] == cand["index"], f"{name}: index mismatch"
        assert ref["left_index"] == cand["left_index"], f"{name}: left_index mismatch"
        assert ref["right_index"] == cand["right_index"], f"{name}: right_index mismatch"
        return max(
            _compare_numeric_lists(ref["profile"], cand["profile"]),
            _compare_numeric_lists(ref["left_profile"], cand["left_profile"]),
            _compare_numeric_lists(ref["right_profile"], cand["right_profile"]),
        )
    if mode == "stumpi":
        assert ref["snapshot"]["index"] == cand["snapshot"]["index"], f"{name}: snapshot index mismatch"
        assert ref["snapshot"]["evaluated_pairs"] == cand["snapshot"]["evaluated_pairs"]
        return max(
            _compare_numeric_lists(ref["snapshot"]["profile"], cand["snapshot"]["profile"]),
            _compare_numeric_lists(
                [s["latest_left_distance"] for s in ref["steps"]],
                [s["latest_left_distance"] for s in cand["steps"]],
            ),
        )
    if mode == "fluss":
        assert ref["regime_locations"] == cand["regime_locations"], f"{name}: regime mismatch"
        assert ref["arc_counts"] == cand["arc_counts"], f"{name}: arc_counts mismatch"
        return _compare_numeric_lists(ref["cac"], cand["cac"])
    raise ValueError(f"Unsupported mode in parity check: {mode}")


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("--targets", default="native,js,wasm-gc")
    parser.add_argument("--repeats", type=int, default=3)
    parser.add_argument("--scale-sizes", default="4096")
    parser.add_argument("--scale-window", type=int, default=32)
    args = parser.parse_args()

    targets = [t.strip() for t in args.targets.split(",") if t.strip()]
    scale_sizes = [int(x) for x in args.scale_sizes.split(",") if x.strip()]
    for target in targets:
        run(["moon", "build", "--target", target, "--release", "--deny-warn"], target=target)

    data_dir = ROOT / "examples" / "data"
    synth_1024 = [round(math.sin(0.2 * i) + 0.3 * math.cos(0.05 * i), 5) for i in range(1024)]
    workloads = [
        ("co2_real_self_join", json.loads((data_dir / "co2_job.json").read_text("utf-8"))),
        ("elnino_real_stumpi_egress", json.loads((data_dir / "elnino_stream_job.json").read_text("utf-8"))),
        ("sunspots_real_fluss", json.loads((data_dir / "sunspots_fluss_job.json").read_text("utf-8"))),
        (
            "stump_1024_m32",
            {"format": "moonstump/1", "mode": "stump", "window_size": 32, "series": synth_1024},
        ),
    ]

    rows = []
    for name, payload in workloads:
        compact = json.dumps(payload, separators=(",", ":"), allow_nan=False)
        per_target = {}
        parsed_by_target = {}
        hashes_by_target = {}
        for target in targets:
            cmd = _release_command(target, compact)
            # One warmup run
            _, _, warm_out = _run_measured(cmd, target)
            warm_hash = sha256(warm_out.encode("utf-8")).hexdigest()
            parsed = json.loads(warm_out)
            assert parsed["ok"] is True, (name, target, parsed)
            times, peaks = [], []
            for _ in range(args.repeats):
                dt, pk, out = _run_measured(cmd, target)
                assert sha256(out.encode("utf-8")).hexdigest() == warm_hash, f"Non-deterministic {target} on {name}"
                times.append(dt)
                peaks.append(pk)
            parsed_by_target[target] = parsed
            hashes_by_target[target] = warm_hash
            per_target[target] = dict(
                median_seconds=round(statistics.median(times), 4),
                min_seconds=round(min(times), 4),
                max_seconds=round(max(times), 4),
                peak_rss_mib=round(max(peaks), 2),
                output_sha256=warm_hash,
            )

        ref_target = targets[0]
        max_cross_diff = 0.0
        for other in targets[1:]:
            diff = _compare_outputs(parsed_by_target[ref_target], parsed_by_target[other], name)
            assert diff <= 1.0e-12, f"Cross-target diff {ref_target} vs {other} on {name}: {diff}"
            max_cross_diff = max(max_cross_diff, diff)

        rows.append(
            dict(
                workload=name,
                targets=per_target,
                all_byte_identical=len(set(hashes_by_target.values())) == 1,
                max_cross_target_diff=max_cross_diff,
            )
        )

    scale_rows = []
    for n in scale_sizes:
        m = args.scale_window
        per_target = {}
        parsed_by_target = {}
        hashes_by_target = {}
        for target in targets:
            cmd = _scale_bench_command(target, n, m)
            _, _, warm_out = _run_measured(cmd, target)
            warm_hash = sha256(warm_out.encode("utf-8")).hexdigest()
            parsed = json.loads(warm_out)
            assert parsed["n"] == n and parsed["m"] == m, (target, parsed)
            times, peaks = [], []
            for _ in range(args.repeats):
                dt, pk, out = _run_measured(cmd, target)
                assert sha256(out.encode("utf-8")).hexdigest() == warm_hash, f"Non-deterministic scale_bench {target} n={n}"
                times.append(dt)
                peaks.append(pk)
            med_s = statistics.median(times)
            pairs = int(parsed["evaluated_pairs"])
            parsed_by_target[target] = parsed
            hashes_by_target[target] = warm_hash
            per_target[target] = dict(
                median_seconds=round(med_s, 4),
                min_seconds=round(min(times), 4),
                max_seconds=round(max(times), 4),
                throughput_mpairs_per_s=round(pairs / (med_s * 1_000_000.0), 2) if med_s > 0 else 0.0,
                peak_rss_mib=round(max(peaks), 2),
                output_sha256=warm_hash,
            )

        ref_t = targets[0]
        ref_p = parsed_by_target[ref_t]
        max_sum_diff = 0.0
        for other in targets[1:]:
            op = parsed_by_target[other]
            for key in ("evaluated_pairs", "motif_a", "motif_b", "discord_idx", "regime_cut", "index_xor"):
                assert ref_p[key] == op[key], f"Scale bench {key} mismatch {ref_t} vs {other} at n={n}: {ref_p[key]} vs {op[key]}"
            diff = abs(float(ref_p["profile_sum"]) - float(op["profile_sum"]))
            assert diff <= 1.0e-9, f"Scale bench profile_sum diff {ref_t} vs {other} at n={n}: {diff}"
            max_sum_diff = max(max_sum_diff, diff)

        scale_rows.append(
            dict(
                workload=f"scale_n{n}_m{m}",
                series_length=n,
                window_size=m,
                evaluated_pairs=int(ref_p["evaluated_pairs"]),
                regime_cut=int(ref_p["regime_cut"]),
                targets=per_target,
                all_byte_identical=len(set(hashes_by_target.values())) == 1,
                max_profile_sum_diff=max_sum_diff,
            )
        )

    out_dir = ROOT / "artifacts"
    out_dir.mkdir(exist_ok=True)
    report = dict(
        evidence_base(
            targets[0],
            [
                [
                    "python",
                    "tools/parity_bench.py",
                    "--targets",
                    args.targets,
                    "--repeats",
                    str(args.repeats),
                    "--scale-sizes",
                    args.scale_sizes,
                ]
            ],
        ),
        status="passed",
        timestamp_utc=datetime.now(timezone.utc).isoformat(),
        targets_checked=targets,
        workloads=rows,
        scale_throughput=scale_rows,
    )
    (out_dir / "parity-bench.json").write_text(json.dumps(report, indent=2) + "\n", encoding="utf-8")
    print("Cross-backend parity & benchmark passed:")
    print(json.dumps({"workloads": rows, "scale_throughput": scale_rows}, indent=2))


if __name__ == "__main__":
    main()
