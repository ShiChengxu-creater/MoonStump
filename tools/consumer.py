"""Consume a clean Git archive and actual `moon package` ZIP in separate external modules."""
import argparse
from datetime import datetime, timezone
from hashlib import sha256
from io import BytesIO
import json
from pathlib import Path, PurePosixPath
import re
import subprocess
import tempfile
import zipfile

from common import ROOT, evidence_base, run

CONSUMER_TESTS = r'''///|
test "consumer C1 stats and MASS distance profile" {
  let stats = @stump.SeriesStats::prepare([1.0e8 + 1.0, 1.0e8 + 2.0, 1.0e8 + 3.0, 1.0e8 + 2.0], 3)
  assert_eq(stats.valid_window_count(), 2)
  let dp = @stump.distance_profile([1.0, 2.0, 3.0], [5.0, 7.0, 9.0, 0.0, 0.0])
  assert_eq(dp.nearest_index(), 0)
  assert_true(dp.nearest_distance() <= 1.0e-7)
}

///|
test "consumer C2 self-join and AB-join profiles" {
  let ts = [0.0, 1.0, 2.0, 0.0, 0.0, 1.0, 2.0, 0.0, 3.0, -2.0, 4.0, 1.0]
  let mp = @stump.stump(ts, 4)
  assert_eq(mp.index()[0], 4)
  let ab = @stump.stump_ab([0.0, 1.0, 2.0, 0.0], ts, 4)
  assert_eq(ab.index_ab()[0], 0)
}

///|
test "consumer C3 motifs and discords skip NaN windows" {
  let nan = 0.0 / 0.0
  let ts = [
    0.0, 1.0, 2.0, 0.0, 0.0, 1.0, 2.0, 0.0, 0.0, 3.0, -3.0, 4.0,
    0.0, 1.0, 2.0, 0.0, 0.0, 1.0, 2.0, 0.0, nan, 1.0, 2.0, 0.0,
  ]
  let mp = @stump.stump(ts, 4)
  let motifs = @stump.top_motifs(mp, ts, 1)
  assert_eq(motifs.motifs()[0].primary_pair(), (0, 4))
  let discords = @stump.top_discords(mp, 2)
  assert_eq(discords.skipped_invalid(), 4)
  assert_true(discords.discords()[0].index() < 17)
}

///|
test "consumer C4 Stumpi sliding egress and budget snapshot safety" {
  let cfg = @stump.StumpConfig::new(max_history_windows=4)
  let grow = @stump.Stumpi::new([1.0, 2.0, 4.0, 3.0, 5.0, 2.0], 3, config=cfg)
  let before = grow.snapshot()
  try grow.update(8.0) catch {
    e => assert_true(e is @stump.BudgetExceeded(_))
  } noraise {
    _ => fail("budget exceeded not raised")
  }
  assert_eq(grow.snapshot(), before)

  let slide = @stump.Stumpi::new([1.0, 2.0, 4.0, 3.0, 5.0, 2.0], 3, egress=true, config=cfg)
  let rep = slide.update(8.0)
  assert_eq(rep.profile_length(), 4)
}

///|
test "consumer C5 FLUSS regime segmentation" {
  let idx = [2, 3, 0, 1, 6, 7, 4, 5]
  let res = @stump.fluss(idx, 2, 2, excl_factor=1)
  assert_eq(res.regime_locations(), [3])
  assert_eq(res.cac()[3], 0.0)
}

///|
test "consumer exchange JSON job execution" {
  let out = @json.parse(
    @job.execute_json(
      "{\"format\":\"moonstump/1\",\"mode\":\"mass\",\"query\":[1,2,3],\"series\":[1,2,3,4]}",
    ),
  )
  guard out is Object(fields) else { fail("expected object") }
  assert_eq(fields.get("ok"), Some(Json::boolean(true)))
}
'''


def unpack(data: bytes, destination: Path) -> int:
    with zipfile.ZipFile(BytesIO(data)) as archive:
        names = set()
        for entry in archive.infolist():
            path = PurePosixPath(entry.filename.replace("\\", "/"))
            assert not path.is_absolute() and ".." not in path.parts
            assert path.parts and path.parts[0] not in (".git", "_build", ".mooncakes", "artifacts")
            assert not any(":" in part for part in path.parts)
            name = path.as_posix()
            assert name not in names, f"duplicate archive path: {name}"
            names.add(name)
            target = destination.joinpath(*path.parts).resolve()
            assert target.is_relative_to(destination.resolve())
            if entry.is_dir():
                target.mkdir(parents=True, exist_ok=True)
            else:
                target.parent.mkdir(parents=True, exist_ok=True)
                target.write_bytes(archive.read(entry))
    required = {
        "moon.mod",
        "moon.pkg",
        "LICENSE",
        "README.md",
        "THIRD_PARTY.md",
        "AI_USAGE.md",
        "pkg.generated.mbti",
        "types.mbt",
        "stats.mbt",
        "mass.mbt",
        "stump.mbt",
        "stump_ab.mbt",
        "mining.mbt",
        "stumpi.mbt",
        "fluss.mbt",
        "exchange/moon.pkg",
        "examples/co2_seasonality/main.mbt",
        "examples/co2_monitoring/main.mbt",
        "examples/scale_bench/main.mbt",
    }
    assert required <= names, required - names
    return len(names)


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("--target", choices=["native", "js", "wasm-gc"], required=True)
    args = parser.parse_args()

    assert not run(["git", "status", "--porcelain"], capture=True).stdout.strip(), (
        "Commit source before checking exact Git archive and package contents"
    )
    source = subprocess.run(["git", "archive", "--format=zip", "HEAD"], cwd=ROOT, check=True, capture_output=True).stdout
    run(["moon", "package"], target=args.target)
    mod_text = (ROOT / "moon.mod").read_text("utf-8")
    mod_name = re.search(r'^name\s*=\s*"([^"]+)"', mod_text, re.M)[1]
    version = re.search(r'^version\s*=\s*"([^"]+)"', mod_text, re.M)[1]
    slug = mod_name.replace("/", "-")
    package = ROOT / "_build" / "publish" / f"{slug}-{version}.zip"
    data = package.read_bytes()
    assert len(data) <= 64 * 1024 * 1024

    base = ROOT / "artifacts"
    base.mkdir(exist_ok=True)
    workspace = Path(tempfile.mkdtemp(prefix=f"consumer-{args.target}-", dir=base)).resolve()
    test_count = 6
    modes = []

    for mode, archive in [("source", source), ("package", data)]:
        work = workspace / mode
        library = work / "library"
        library.mkdir(parents=True)
        count = unpack(archive, library)
        consumer = work / "consumer"
        consumer.mkdir()
        (work / "moon.work").write_text('members = [ "./library", "./consumer" ]\n', encoding="utf-8")
        (consumer / "moon.mod").write_text(
            f'name = "local/moonstump_consumer"\nversion = "0.0.0"\nimport {{ "{mod_name}@{version}" }}\n',
            encoding="utf-8",
        )
        (consumer / "moon.pkg").write_text(
            f'import {{\n  "{mod_name}" @stump,\n  "{mod_name}/exchange" @job,\n  "moonbitlang/core/json",\n}} for "test"\n',
            encoding="utf-8",
        )
        (consumer / "consumer_test.mbt").write_text(CONSUMER_TESTS, encoding="utf-8")
        run(["moon", "check", "--target", args.target, "--deny-warn", str(consumer)], cwd=work, target=args.target)
        result = run(
            ["moon", "test", "--target", args.target, "--deny-warn", str(consumer)],
            cwd=work,
            target=args.target,
            capture=True,
        )
        assert f"Total tests: {test_count}, passed: {test_count}, failed: 0" in result.stdout, result.stdout + result.stderr
        modes.append(dict(mode=mode, tests=test_count, archive_entries=count))

    report = dict(
        evidence_base(args.target, [["python", "tools/consumer.py", "--target", args.target], ["moon", "package"]]),
        status="passed",
        timestamp_utc=datetime.now(timezone.utc).isoformat(),
        package_sha256=sha256(data).hexdigest(),
        modes=modes,
        dependency_resolution="explicit local workspace members; no registry installation",
    )
    (base / f"consumer-{args.target}.json").write_text(json.dumps(report, indent=2) + "\n", encoding="utf-8")
    print(f"Consumer {args.target}: Git snapshot {test_count}/{test_count}, moon package ZIP {test_count}/{test_count}; {package.name}")


if __name__ == "__main__":
    main()
