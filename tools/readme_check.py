"""Compile and execute fenced MoonBit (`moonbit` / `mbt`) examples in README.md."""
from datetime import datetime, timezone
import json
from pathlib import Path
import re
import tempfile

from common import ROOT, evidence_base, run


def main():
    readme = (ROOT / "README.md").read_text("utf-8")
    blocks = re.findall(r"```(?:moonbit|mbt)\r?\n(.*?)```", readme, re.S)
    assert blocks, "Expected at least one runnable ```moonbit code block in README.md"

    mod_text = (ROOT / "moon.mod").read_text("utf-8")
    mod_name = re.search(r'^name\s*=\s*"([^"]+)"', mod_text, re.M)[1]
    version = re.search(r'^version\s*=\s*"([^"]+)"', mod_text, re.M)[1]

    base = ROOT / "artifacts"
    base.mkdir(exist_ok=True)
    work = Path(tempfile.mkdtemp(prefix="readme-check-", dir=base)).resolve()
    consumer = work / "readme_consumer"
    consumer.mkdir()
    rel_root = Path("..").joinpath("..", "..")
    (work / "moon.work").write_text(f'members = [ "{ROOT.as_posix()}", "./readme_consumer" ]\n', encoding="utf-8")
    (consumer / "moon.mod").write_text(
        f'name = "local/readme_consumer"\nversion = "0.0.0"\nimport {{ "{mod_name}@{version}" }}\n',
        encoding="utf-8",
    )
    (consumer / "moon.pkg").write_text(
        f'import {{\n  "{mod_name}" @stump,\n}} for "test"\n',
        encoding="utf-8",
    )
    combined = "\n\n".join(blocks) + "\n"
    (consumer / "readme_test.mbt").write_text(combined, encoding="utf-8")

    res = run(["moon", "test", "--target", "js", "--deny-warn", str(consumer)], cwd=work, target="js", capture=True)
    assert f"Total tests: {len(blocks)}, passed: {len(blocks)}, failed: 0" in res.stdout, res.stdout + res.stderr

    report = dict(
        evidence_base("js", [["python", "tools/readme_check.py"]]),
        status="passed",
        timestamp_utc=datetime.now(timezone.utc).isoformat(),
        blocks_verified=len(blocks),
    )
    (base / "readme.json").write_text(json.dumps(report, indent=2) + "\n", encoding="utf-8")
    print(f"README check passed: {len(blocks)} runnable MoonBit block(s) verified")


if __name__ == "__main__":
    main()
