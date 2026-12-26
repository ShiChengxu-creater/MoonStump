# Registry Releases

This document records exact, immutable `mooncakes.io` publications of `ShiChengxu/moonstump` and their independent standalone verification results.

## 0.1.1 — Hardening & Cross-Backend Parity Candidate (Pending Publication Authorization)

- Scope: API-compatible hardening from Issue #5 / PR #6 (strict FLUSS negative-index rejection, `±1e200` overflow-safe statistics/correlation, 256-step `Stumpi` periodic re-anchoring & `evaluated_pairs` accounting, `top_motifs` zero-distance conditioning floor, 25 tests/target, 21 CLI rejections, and CI-verified 3-backend `--release` byte-identical parity).
- Publication policy: Publish only after all four GitHub Actions CI jobs pass on the exact frozen `0.1.1` candidate commit and the participant authorizes `moon publish`.

## 0.1.0 — Stable Initial Release, Published 2026-12-09 UTC (2026-12-10 CST)

The approved `0.1.0` archive was published after all four exact-head jobs of [CI 48354203439](https://github.com/ShiChengxu-creater/MoonStump/actions/runs/48354203439) passed (`core (wasm-gc)`, `core (native)`, `core (js)` including upstream `STUMPY` differential & paired regression smoke, and `windows` including CLI host, 20-case release boundary audit, and regression smoke). The registry returned `Server status: 200 OK`, and subsequent independent download and metadata verification matched the exact frozen archive.

- Published module: [`ShiChengxu/moonstump@0.1.0`](https://mooncakes.io/docs/ShiChengxu/moonstump@0.1.0)
- Published source commit: [`9f876a74decd461ff6c73329f079c5009bf89e25`](https://github.com/ShiChengxu-creater/MoonStump/tree/9f876a74decd461ff6c73329f079c5009bf89e25)
- Archive SHA-256: `38a31766295a4580d6ae2fd44c75655380124c24bac5fbe6ad44b69ba466d2f5`
- Registry created at: `2026-12-09T16:53:35.040752+00:00`
- Fresh standalone consumers (`js`, `wasm-gc`, Windows `native`/MSVC): `6/6` tests passed per target, resolved strictly from `mooncakes.io` (`source.kind = registry`, `workspace_member = false`, zero ancestor `moon.work` or `path:` overrides).
- Production source verification: all `13` non-test `.mbt` files in the downloaded registry package matched `9f876a7` byte-for-byte after LF normalization.
- README registry verification: both fenced `moonbit` test blocks compiled and passed (`2/2`) against the downloaded registry package on `js`.
- Portable verification report: [registry-0.1.0.json](evidence/registry-0.1.0.json).

Reproduce independently from any clean checkout:

```sh
python tools/registry_consumer.py --version 0.1.0 --source-ref 9f876a7 --expected-sha256 38a31766295a4580d6ae2fd44c75655380124c24bac5fbe6ad44b69ba466d2f5 --readme
```

Post-publication documentation and evidence commits do not modify the immutable `0.1.0` archive published from `9f876a7`; any future code release must publish under a new version.
