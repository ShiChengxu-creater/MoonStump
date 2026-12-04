"""Verify exact published version from mooncakes.io in an isolated directory outside any moon.work."""
import argparse
from datetime import datetime, timezone
import json
from pathlib import Path
import re
import tempfile

from common import ROOT, evidence_base, run
from consumer import CONSUMER_TESTS


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("--version", required=True)
    parser.add_argument("--expected-sha256", default=None)
    args = parser.parse_args()

    mod_text = (ROOT / "moon.mod").read_text("utf-8")
    mod_name = re.search(r'^name\s*=\s*"([^"]+)"', mod_text, re.M)[1]

    view_out = run(["moon", "view", f"{mod_name}@{args.version}", "--json"], capture=True).stdout
    view_meta = json.loads(view_out)
    if args.expected_sha256:
        assert args.expected_sha256 in view_out, f"Checksum {args.expected_sha256} not found in moon view output"

    temp_root = Path(tempfile.mkdtemp(prefix="moonstump-registry-consumer-")).resolve()
    assert not any((p / "moon.work").exists() for p in [temp_root, *temp_root.parents])

    (temp_root / "moon.mod").write_text('name = "external/registry_check"\nversion = "0.0.0"\n', encoding="utf-8")
    run(["moon", "add", f"{mod_name}@{args.version}"], cwd=temp_root)
    (temp_root / "moon.pkg").write_text(
        f'import {{\n  "{mod_name}" @stump,\n  "{mod_name}/exchange" @job,\n  "moonbitlang/core/json",\n}} for "test"\n',
        encoding="utf-8",
    )
    (temp_root / "consumer_test.mbt").write_text(CONSUMER_TESTS, encoding="utf-8")

    tree_json = json.loads(run(["moon", "tree", "--json"], cwd=temp_root, capture=True).stdout)
    dep_str = json.dumps(tree_json)
    assert '"registry"' in dep_str and '"workspace_member": false' in dep_str.lower(), tree_json

    checked = []
    for target in ("wasm-gc", "js", "native"):
        res = run(["moon", "test", "--target", target, "--deny-warn"], cwd=temp_root, target=target, capture=True)
        assert "Total tests: 6, passed: 6, failed: 0" in res.stdout, res.stdout
        checked.append(target)

    out_dir = ROOT / "artifacts"
    out_dir.mkdir(exist_ok=True)
    report = dict(
        evidence_base("js", [["python", "tools/registry_consumer.py", "--version", args.version]]),
        status="passed",
        timestamp_utc=datetime.now(timezone.utc).isoformat(),
        verified_version=args.version,
        targets=checked,
        registry_metadata=view_meta,
    )
    (out_dir / f"registry-{args.version}.json").write_text(json.dumps(report, indent=2) + "\n", encoding="utf-8")
    print(f"Registry consumer verified {mod_name}@{args.version} across {checked}")


if __name__ == "__main__":
    main()
