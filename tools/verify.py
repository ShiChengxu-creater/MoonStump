"""Reproduce one target's complete verification pipeline on a clean Git commit."""
import argparse
from datetime import datetime, timezone
import json
import sys

from common import ROOT, evidence_base, run

EXPECTED_EXAMPLES = {
    "co2_seasonality": ["co2_seasonality: len=209 valid=49 skipped_nan=160 motif=(133,181)"],
    "co2_monitoring": ["co2_monitoring: weeks=2284 valid=1767 skipped_nan=466 stream_steps=1764 repairs=22400 peak_step=244 motif=(750,1272) regimes=[335,508]"],
    "elnino_stream": ["elnino_stream: steps=60 peak_step=30 ab_pairs=1813"],
    "sunspots_regime": ["sunspots_regime: profile_len=299 regime_cut=217 year=1917"],
}


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("--target", choices=["native", "js", "wasm-gc"], required=True)
    args = parser.parse_args()

    assert not run(["git", "status", "--porcelain"], capture=True).stdout.strip(), "Commit changes before running verify.py"
    history = int(run(["git", "rev-list", "--count", "HEAD"], capture=True).stdout)
    assert history >= 10, f"Expected at least 10 genuine commits, found {history}"

    run([sys.executable, "tools/check.py", "--target", args.target], target=args.target)

    examples = {}
    for name, expected in EXPECTED_EXAMPLES.items():
        res = run(["moon", "run", f"examples/{name}", "--target", args.target, "--deny-warn"], target=args.target, capture=True)
        lines = [ln for ln in res.stdout.strip().splitlines() if ln.strip()]
        assert lines == expected, f"Example {name} mismatch on {args.target}: got {lines}, expected {expected}"
        examples[name] = lines

    run([sys.executable, "tools/reference.py", "--target", args.target], target=args.target)
    run([sys.executable, "tools/consumer.py", "--target", args.target], target=args.target)

    if args.target == "js":
        run([sys.executable, "tools/cli_check.py"], target="js")
        run([sys.executable, "tools/release_check.py"], target="js")
        run([sys.executable, "tools/readme_check.py"], target="js")

    run(["moon", "info"], target=args.target)
    run(["git", "diff", "--exit-code"])

    out_dir = ROOT / "artifacts"
    out_dir.mkdir(exist_ok=True)
    report = dict(
        evidence_base(args.target, [["python", "tools/verify.py", "--target", args.target]]),
        status="passed",
        timestamp_utc=datetime.now(timezone.utc).isoformat(),
        commit_count=history,
        examples=examples,
    )
    (out_dir / f"verification-{args.target}.json").write_text(json.dumps(report, indent=2) + "\n", encoding="utf-8")
    print(f"Project verification passed: {args.target}, {history} commits")


if __name__ == "__main__":
    main()
