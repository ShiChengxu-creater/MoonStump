"""Verify an exact published module in a fresh standalone project without workspace overrides.

This is an opt-in network check, separate from offline source/ZIP verification.
It never publishes, reads credentials, or replaces a dependency with local source.
"""
import argparse
from datetime import datetime, timezone
from hashlib import sha256
import json
from pathlib import Path
import platform
import re
import subprocess
import tempfile
import urllib.request

from common import ROOT, build_environment
from consumer import CONSUMER_TESTS


def _verify_tree(tree: dict, module: str, version: str) -> None:
    assert tree.get("status") == "success", tree
    candidates = [item for item in tree.get("modules", []) if item.get("name") == module]
    assert len(candidates) == 1, tree
    item = candidates[0]
    assert item.get("version") == version, item
    assert item.get("source", {}).get("kind") == "registry", item
    assert not item.get("workspace_member"), item


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("--version", required=True)
    parser.add_argument("--source-ref", help="Optional Git revision to compare published production .mbt files")
    parser.add_argument("--expected-sha256", help="Optional checksum of the previously verified published ZIP")
    parser.add_argument("--readme", action="store_true", help="Also execute the fenced MoonBit README examples from the registry")
    parser.add_argument("--target", choices=["native", "js", "wasm-gc"], action="append")
    parser.add_argument("--output", type=Path, help="Parent for fresh consumer and detailed machine evidence (defaults to artifacts)")
    parser.add_argument("--portable-out", type=Path, help="Optional path to write a machine-path-free portable JSON summary")
    args = parser.parse_args()

    assert re.fullmatch(r"\d+\.\d+\.\d+(?:-[A-Za-z0-9.-]+)?", args.version), "Unexpected version"
    mod_text = (ROOT / "moon.mod").read_text(encoding="utf-8")
    module = re.search(r'^name\s*=\s*"([^"]+)"', mod_text, re.M)[1]

    base = (args.output or ROOT / "artifacts").resolve()
    base.mkdir(parents=True, exist_ok=True)
    work = Path(tempfile.mkdtemp(prefix="registry-consumer-", dir=base)).resolve()
    for directory in [work, *work.parents]:
        assert not (directory / "moon.work").exists(), f"Workspace override found: {directory}"
    assert not (work / ".mooncakes").exists()

    (work / "moon.mod").write_text(
        'name = "local/moonstump_registry_consumer"\n'
        'version = "0.0.0"\n'
        'preferred_target = "wasm-gc"\n',
        encoding="utf-8",
    )
    (work / "moon.pkg").write_text(
        f'import {{\n  "{module}" @stump,\n  "{module}/exchange" @job,\n  "moonbitlang/core/json",\n}} for "test"\n',
        encoding="utf-8",
    )
    (work / "consumer_test.mbt").write_text(CONSUMER_TESTS, encoding="utf-8")
    test_count = 6

    commands = []
    proxies = urllib.request.getproxies()

    def run_cmd(command: list[str], target: str = "wasm-gc", directory: Path = work) -> str:
        env = build_environment(target)
        # Inherit the system proxy without printing or persisting its URL.
        for scheme in ("http", "https"):
            if scheme in proxies and not env.get(scheme + "_proxy") and not env.get(scheme.upper() + "_PROXY"):
                env[scheme.upper() + "_PROXY"] = proxies[scheme]
        if proxies.get("https") and "GIT_CONFIG_COUNT" not in env:
            env.update(
                GIT_CONFIG_COUNT="1",
                GIT_CONFIG_KEY_0="http.proxy",
                GIT_CONFIG_VALUE_0=proxies["https"],
            )
        result = subprocess.run(
            command,
            cwd=directory,
            env=env,
            capture_output=True,
            text=True,
            encoding="utf-8",
            errors="replace",
            timeout=240,
        )
        commands.append(
            dict(
                command=command,
                directory=str(directory.relative_to(work)).replace("\\", "/"),
                exit_code=result.returncode,
            )
        )
        if result.returncode:
            raise RuntimeError(f"Command failed: {command!r}\n{result.stdout}\n{result.stderr}")
        return result.stdout

    metadata = json.loads(run_cmd(["moon", "view", f"{module}@{args.version}", "--json"]))
    assert metadata.get("status") == "success", metadata
    release = metadata["result"]
    assert release["module"] == module and release["version"] == args.version, release
    assert not release.get("yanked"), "Requested release was deprecated/yanked"
    archive_checksum = release["metadata"]["checksum"]
    created_at = release["metadata"].get("created_at") or release.get("created_at")
    if args.expected_sha256:
        assert archive_checksum == args.expected_sha256, (
            f"Registry archive checksum {archive_checksum} differs from expected {args.expected_sha256}"
        )
    (work / "registry-metadata.json").write_text(json.dumps(metadata, indent=2) + "\n", encoding="utf-8")

    run_cmd(["moon", "add", f"{module}@{args.version}"])
    tree_text = run_cmd(["moon", "tree", "--json"])
    (work / "dependency-tree.json").write_text(tree_text, encoding="utf-8")
    _verify_tree(json.loads(tree_text), module, args.version)

    manifests = list((work / ".mooncakes").rglob("moon.mod"))
    resolved = []
    for manifest in manifests:
        text = manifest.read_text(encoding="utf-8")
        if re.search(r'^name\s*=\s*"' + re.escape(module) + '"', text, re.M):
            assert re.search(r'^version\s*=\s*"' + re.escape(args.version) + '"', text, re.M), text
            assert not manifest.parent.is_symlink()
            resolved.append(manifest.parent.resolve())
    assert len(resolved) == 1, f"Expected exact registry dependency, found {resolved}"
    dependency = resolved[0]
    assert dependency.is_relative_to(work / ".mooncakes")
    assert "path:" not in (work / "moon.mod").read_text(encoding="utf-8")

    expected_ref = None
    production_hashes = []
    if args.source_ref:
        expected_ref = subprocess.run(
            ["git", "rev-parse", "--verify", args.source_ref + "^{commit}"],
            cwd=ROOT,
            check=True,
            capture_output=True,
            text=True,
            encoding="utf-8",
        ).stdout.strip()
        files = subprocess.run(
            ["git", "ls-tree", "-r", "--name-only", expected_ref],
            cwd=ROOT,
            check=True,
            capture_output=True,
            text=True,
            encoding="utf-8",
        ).stdout.splitlines()
        for name in sorted(files):
            if name.endswith(".mbt") and not name.endswith(("_test.mbt", "_wbtest.mbt")):
                original = subprocess.run(
                    ["git", "show", f"{expected_ref}:{name}"],
                    cwd=ROOT,
                    check=True,
                    capture_output=True,
                ).stdout.replace(b"\r\n", b"\n")
                published = (dependency / name).read_bytes().replace(b"\r\n", b"\n")
                assert original == published, f"Published source differs: {name}"
                production_hashes.append(dict(file=name, sha256_lf=sha256(published).hexdigest()))

    results = []
    for target in args.target or ["js", "wasm-gc", "native"]:
        for verb in ("check", "build"):
            run_cmd(["moon", verb, "--target", target, "--deny-warn"], target)
        output = run_cmd(["moon", "test", "--target", target, "--deny-warn"], target)
        assert f"Total tests: {test_count}, passed: {test_count}, failed: 0" in output, output
        results.append(dict(target=target, tests=test_count, passed=test_count))
        print(f"Registry consumer {target}: {test_count}/{test_count} passed ({module}@{args.version})", flush=True)

    readme_result = None
    if args.readme:
        readme_text = (ROOT / "README.md").read_text(encoding="utf-8")
        blocks = re.findall(r"```(?:moonbit|mbt)\r?\n(.*?)```", readme_text, re.S)
        if not blocks and expected_ref:
            readme_text = subprocess.run(
                ["git", "show", f"{expected_ref}:README.md"],
                cwd=ROOT,
                check=True,
                capture_output=True,
                text=True,
                encoding="utf-8",
            ).stdout
            blocks = re.findall(r"```(?:moonbit|mbt)\r?\n(.*?)```", readme_text, re.S)
        assert len(blocks) >= 2, f"Expected runnable MoonBit README blocks, found {len(blocks)}"

        app = work / "readme-consumer"
        app.mkdir()
        (app / "moon.mod").write_text(
            'name = "local/moonstump_readme_consumer"\nversion = "0.0.0"\npreferred_target = "js"\n',
            encoding="utf-8",
        )
        run_cmd(["moon", "add", f"{module}@{args.version}"], "js", app)
        (app / "moon.pkg").write_text(
            f'import {{\n  "{module}" @stump,\n}} for "test"\n',
            encoding="utf-8",
        )
        formatted = []
        for block in blocks:
            stripped = block.strip()
            if not stripped.startswith("///|"):
                stripped = "///|\n" + stripped
            formatted.append(stripped)
        (app / "readme_test.mbt").write_text("\n\n".join(formatted) + "\n", encoding="utf-8")

        out_readme = run_cmd(["moon", "test", "--target", "js", "--deny-warn"], "js", app)
        assert f"Total tests: {len(blocks)}, passed: {len(blocks)}, failed: 0" in out_readme, out_readme
        tree_readme = run_cmd(["moon", "tree", "--json"], "js", app)
        _verify_tree(json.loads(tree_readme), module, args.version)
        (app / "dependency-tree.json").write_text(tree_readme, encoding="utf-8")
        readme_result = dict(
            target="js",
            blocks_verified=len(blocks),
            dependency_source="registry",
        )
        print(f"Registry README example: {len(blocks)}/{len(blocks)} blocks passed, no workspace override", flush=True)

    toolchain = run_cmd(["moon", "version", "--all"]).strip()
    executed_at = datetime.now(timezone.utc).isoformat()
    full_report = dict(
        status="passed",
        executed_at=executed_at,
        module=module,
        version=args.version,
        registry_created_at=created_at,
        workspace=str(work),
        dependency=str(dependency),
        resolution="Mooncakes registry; no moon.work or local path replacement",
        compared_source_commit=expected_ref,
        production_files=production_hashes,
        registry_archive_sha256=archive_checksum,
        readme=readme_result,
        targets=results,
        commands=commands,
        platform=platform.platform(),
        toolchain=toolchain,
    )
    out_file = work / "registry-verification.json"
    out_file.write_text(json.dumps(full_report, indent=2) + "\n", encoding="utf-8")
    print("Evidence: " + str(out_file), flush=True)

    if args.portable_out:
        portable = dict(
            status="passed",
            executed_at=executed_at,
            module=module,
            version=args.version,
            registry_created_at=created_at,
            resolution="Mooncakes registry; no moon.work or local path replacement",
            compared_source_commit=expected_ref,
            production_files_matched=len(production_hashes),
            production_files=production_hashes,
            registry_archive_sha256=archive_checksum,
            readme=readme_result,
            targets=results,
            platform=platform.platform(),
            toolchain=toolchain,
        )
        args.portable_out.parent.mkdir(parents=True, exist_ok=True)
        args.portable_out.write_text(json.dumps(portable, indent=2) + "\n", encoding="utf-8")
        print("Portable evidence: " + str(args.portable_out), flush=True)


if __name__ == "__main__":
    main()
