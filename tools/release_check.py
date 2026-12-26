"""Exercise real-data CLI jobs, byte-repeatability, and 21 adversarial/boundary rejections."""
from datetime import datetime, timezone
from hashlib import sha256
import json
from pathlib import Path
import subprocess
import tempfile

from common import ROOT, evidence_base, run


def main():
    run(["moon", "build", "--target", "js", "--deny-warn"], target="js")
    base = ROOT / "artifacts"
    base.mkdir(exist_ok=True)
    work = Path(tempfile.mkdtemp(prefix="release-check-", dir=base)).resolve()
    adapter = ROOT / "tools" / "moonstump.mjs"

    def run_cli(in_path: Path, out_path: Path | None = None):
        cmd = ["node", str(adapter), str(in_path)]
        if out_path is not None:
            cmd.extend(["--out", str(out_path)])
        return subprocess.run(
            cmd,
            cwd=ROOT,
            capture_output=True,
            text=True,
            encoding="utf-8",
            errors="strict",
            timeout=60,
        )

    # 1. Verify committed real-dataset JSON jobs + byte-for-byte determinism
    real_jobs = [
        ("co2_job.json", lambda r: r["ok"] and r["length"] == 469 and r["discords"]["skipped_invalid"] > 0),
        ("elnino_stream_job.json", lambda r: r["ok"] and r["egress"] is True and len(r["steps"]) == 60),
        ("sunspots_fluss_job.json", lambda r: r["ok"] and r["regime_locations"] == [217]),
    ]
    real_results = []
    for fname, predicate in real_jobs:
        job_path = ROOT / "examples" / "data" / fname
        r1 = run_cli(job_path)
        r2 = run_cli(job_path)
        assert r1.returncode == 0 and r2.returncode == 0, (fname, r1.stderr, r1.stdout)
        assert r1.stdout == r2.stdout, f"Non-deterministic CLI output on {fname}"
        parsed = json.loads(r1.stdout)
        assert predicate(parsed), (fname, parsed)
        real_results.append(
            dict(
                job=fname,
                output_sha256=sha256(r1.stdout.encode("utf-8")).hexdigest(),
                output_bytes=len(r1.stdout.encode("utf-8")),
            )
        )

    # 2. Verify 20 adversarial / boundary rejections produce ok=false, exit 2, and no output file
    rejections = [
        ("missing_format", {"mode": "stump", "window_size": 3, "series": [1, 2, 3, 4]}),
        ("bad_format", {"format": "moonstump/99", "mode": "stump", "window_size": 3, "series": [1, 2, 3, 4]}),
        ("missing_mode", {"format": "moonstump/1"}),
        ("unknown_mode", {"format": "moonstump/1", "mode": "dtw"}),
        ("unknown_root_key", {"format": "moonstump/1", "mode": "mass", "query": [1, 2, 3], "series": [1, 2, 3, 4], "bogus": 1}),
        ("unknown_config_key", {"format": "moonstump/1", "mode": "stump", "window_size": 3, "series": [1, 2, 3, 4], "config": {"bogus": 1}}),
        ("window_too_small", {"format": "moonstump/1", "mode": "stump", "window_size": 2, "series": [1, 2, 3, 4]}),
        ("window_exceeds_series", {"format": "moonstump/1", "mode": "stump", "window_size": 6, "series": [1, 2, 3, 4]}),
        ("non_integer_window", {"format": "moonstump/1", "mode": "stump", "window_size": 3.5, "series": [1, 2, 3, 4]}),
        ("negative_exclusion_zone", {"format": "moonstump/1", "mode": "stump", "window_size": 3, "series": [1, 2, 3, 4], "config": {"exclusion_zone": -1}}),
        ("zero_sigma_threshold", {"format": "moonstump/1", "mode": "stump", "window_size": 3, "series": [1, 2, 3, 4], "config": {"sigma_threshold": 0.0}}),
        ("series_length_budget", {"format": "moonstump/1", "mode": "stump", "window_size": 3, "series": [1, 2, 3, 4, 5], "config": {"max_series_length": 4}}),
        ("pair_eval_budget", {"format": "moonstump/1", "mode": "stump", "window_size": 3, "series": [1, 2, 3, 4, 5, 6, 7], "config": {"max_pair_evaluations": 2}}),
        ("stumpi_history_budget", {"format": "moonstump/1", "mode": "stumpi", "window_size": 3, "egress": False, "series": [1, 2, 3, 4, 5], "stream": [6, 7], "config": {"max_history_windows": 3}}),
        ("mass_null_in_query", {"format": "moonstump/1", "mode": "mass", "query": [1, None, 3], "series": [1, 2, 3, 4]}),
        ("series_string_element", {"format": "moonstump/1", "mode": "stump", "window_size": 3, "series": [1, "bad", 3, 4]}),
        ("motifs_zero_k", {"format": "moonstump/1", "mode": "stump", "window_size": 3, "top_k_motifs": 0, "series": [1, 2, 3, 4, 5, 6]}),
        ("fluss_num_regimes_one", {"format": "moonstump/1", "mode": "fluss", "mp_index": [2, 3, 0, 1], "subseq_len": 2, "num_regimes": 1, "excl_factor": 1}),
        ("fluss_index_oob", {"format": "moonstump/1", "mode": "fluss", "mp_index": [0, 99, 1, 2], "subseq_len": 2, "num_regimes": 2, "excl_factor": 1}),
        ("fluss_index_neg_two", {"format": "moonstump/1", "mode": "fluss", "mp_index": [-2, 1, 0, 2], "subseq_len": 2, "num_regimes": 2, "excl_factor": 1}),
        ("fluss_custom_iac_len", {"format": "moonstump/1", "mode": "fluss", "mp_index": [2, 3, 0, 1], "subseq_len": 2, "num_regimes": 2, "excl_factor": 1, "custom_iac": [1.0, 1.0]}),
    ]

    rejected = []
    for label, payload in rejections:
        in_p = work / f"bad-{label}.json"
        out_p = work / f"out-{label}.json"
        in_p.write_text(json.dumps(payload), encoding="utf-8")
        res = run_cli(in_p, out_p)
        assert res.returncode == 2, (label, res.returncode, res.stdout, res.stderr)
        assert not out_p.exists(), f"Partial output created on failed job {label}"
        parsed = json.loads(res.stdout)
        assert parsed.get("ok") is False and isinstance(parsed.get("error"), str), (label, parsed)
        rejected.append(label)

    report = dict(
        evidence_base("js", [["python", "tools/release_check.py"]]),
        status="passed",
        timestamp_utc=datetime.now(timezone.utc).isoformat(),
        real_jobs=real_results,
        rejection_count=len(rejected),
        rejections=rejected,
    )
    (base / "release-check.json").write_text(json.dumps(report, indent=2) + "\n", encoding="utf-8")
    print(f"Release boundary audit passed: {len(real_results)} deterministic real CLI jobs, {len(rejected)} invalid jobs rejected cleanly")


if __name__ == "__main__":
    main()
