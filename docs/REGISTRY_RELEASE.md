# Registry Releases

This document records exact, immutable `mooncakes.io` publications of `ShiChengxu/moonstump` and their independent standalone verification results.

## 0.2.0 — MoonBit `1.0.0-rc3` Compatibility & `--release` Test Release, Published 2026-12-29 UTC

The approved `0.2.0` archive was published after all four exact-head jobs of [CI 52535111682](https://github.com/ShiChengxu-creater/MoonStump/actions/runs/52535111682) passed under **`moonc v1.0.0-rc3+59b6157b9`** (`core (wasm-gc)`, `core (native)`, `core (js)` including debug + `--release` tests, upstream `STUMPY` differential, 4K three-backend `--release` byte-identical parity `tools/parity_bench.py`, and regression smoke, plus `windows` including debug + `--release` tests, CLI host, 21-case release boundary audit, and regression smoke). The registry returned `Server status: 200 OK`, and subsequent independent download and metadata verification matched the exact frozen archive.

- Published module: [`ShiChengxu/moonstump@0.2.0`](https://mooncakes.io/docs/ShiChengxu/moonstump@0.2.0)
- GitHub Release: [`v0.2.0`](https://github.com/ShiChengxu-creater/MoonStump/releases/tag/v0.2.0)
- Published source commit: [`6c07dacde8c33dad8c28b40a8e9f9680b45dc72b`](https://github.com/ShiChengxu-creater/MoonStump/tree/6c07dacde8c33dad8c28b40a8e9f9680b45dc72b)
- Archive SHA-256: `1e050688e009dae20185352411f7df841c858af6e8c5681b9989515603963b3e`
- Registry created at: `2026-12-29T14:05:47.807009+00:00`
- Fresh standalone consumers (`js`, `wasm-gc`, Windows `native`/MSVC on `moonc v1.0.0-rc3+59b6157b9`): `6/6` tests passed per target, resolved strictly from `mooncakes.io` (`source.kind = registry`, `workspace_member = false`, zero ancestor `moon.work` or `path:` overrides).
- Production source verification: all `15` non-test `.mbt` files in the downloaded registry package matched `6c07dac` byte-for-byte after LF normalization.
- README registry verification: both fenced `moonbit` test blocks compiled and passed (`2/2`) against the downloaded registry package on `js`.
- Portable verification report: [registry-0.2.0.json](evidence/registry-0.2.0.json).

Reproduce independently from any clean checkout:

```sh
python tools/registry_consumer.py --version 0.2.0 --source-ref 6c07dac --expected-sha256 1e050688e009dae20185352411f7df841c858af6e8c5681b9989515603963b3e --readme
```

## 0.1.2 — Large-Scale Throughput, Full CO2 Pipeline & Developer Guide Release, Published 2026-12-26 UTC

The approved `0.1.2` archive was published after all four exact-head jobs of [CI 51913021923](https://github.com/ShiChengxu-creater/MoonStump/actions/runs/51913021923) passed (`core (wasm-gc)`, `core (native)`, `core (js)` including upstream `STUMPY` differential, 4K three-backend `--release` byte-identical parity `tools/parity_bench.py`, and regression smoke, plus `windows` including CLI host, 21-case release boundary audit, and regression smoke). The registry returned `Server status: 200 OK`, and subsequent independent download and metadata verification matched the exact frozen archive.

- Published module: [`ShiChengxu/moonstump@0.1.2`](https://mooncakes.io/docs/ShiChengxu/moonstump@0.1.2)
- GitHub Release: [`v0.1.2`](https://github.com/ShiChengxu-creater/MoonStump/releases/tag/v0.1.2)
- Published source commit: [`622e60a0297a1f493d5ef40211b4fd4fc4e75a2b`](https://github.com/ShiChengxu-creater/MoonStump/tree/622e60a0297a1f493d5ef40211b4fd4fc4e75a2b)
- Archive SHA-256: `8ced9d4324609fd28a8cbd1ef07f484d2166f345ebd5459fc0700abc1285c500`
- Registry created at: `2026-12-26T07:07:48.820666+00:00`
- Fresh standalone consumers (`js`, `wasm-gc`, Windows `native`/MSVC): `6/6` tests passed per target, resolved strictly from `mooncakes.io` (`source.kind = registry`, `workspace_member = false`, zero ancestor `moon.work` or `path:` overrides).
- Production source verification: all `15` non-test `.mbt` files in the downloaded registry package matched `622e60a` byte-for-byte after LF normalization.
- README registry verification: both fenced `moonbit` test blocks compiled and passed (`2/2`) against the downloaded registry package on `js`.
- Portable verification report: [registry-0.1.2.json](evidence/registry-0.1.2.json).

Reproduce independently from any clean checkout:

```sh
python tools/registry_consumer.py --version 0.1.2 --source-ref 622e60a --expected-sha256 8ced9d4324609fd28a8cbd1ef07f484d2166f345ebd5459fc0700abc1285c500 --readme
```

## 0.1.1 — Hardening & Cross-Backend Parity Release, Published 2026-12-26 UTC

The approved `0.1.1` archive was published after all four exact-head jobs of [CI 51909621503](https://github.com/ShiChengxu-creater/MoonStump/actions/runs/51909621503) passed (`core (wasm-gc)`, `core (native)`, `core (js)` including upstream `STUMPY` differential, 3-backend `--release` byte-identical parity `tools/parity_bench.py`, and regression smoke, plus `windows` including CLI host, 21-case release boundary audit, and regression smoke). The registry returned `Server status: 200 OK`, and subsequent independent download and metadata verification matched the exact frozen archive.

- Published module: [`ShiChengxu/moonstump@0.1.1`](https://mooncakes.io/docs/ShiChengxu/moonstump@0.1.1)
- GitHub Release: [`v0.1.1`](https://github.com/ShiChengxu-creater/MoonStump/releases/tag/v0.1.1)
- Published source commit: [`19bd4e182dd4d5184d5a55750a22afa65512ceb4`](https://github.com/ShiChengxu-creater/MoonStump/tree/19bd4e182dd4d5184d5a55750a22afa65512ceb4)
- Archive SHA-256: `e87efa28dabab354c69201b904515d06cdc8bb25c78d8ccc069a7891956beb2b`
- Registry created at: `2026-12-26T06:47:43.711154+00:00`
- Fresh standalone consumers (`js`, `wasm-gc`, Windows `native`/MSVC): `6/6` tests passed per target, resolved strictly from `mooncakes.io` (`source.kind = registry`, `workspace_member = false`, zero ancestor `moon.work` or `path:` overrides).
- Production source verification: all `13` non-test `.mbt` files in the downloaded registry package matched `19bd4e1` byte-for-byte after LF normalization.
- README registry verification: both fenced `moonbit` test blocks compiled and passed (`2/2`) against the downloaded registry package on `js`.
- Portable verification report: [registry-0.1.1.json](evidence/registry-0.1.1.json).

Reproduce independently from any clean checkout:

```sh
python tools/registry_consumer.py --version 0.1.1 --source-ref 19bd4e1 --expected-sha256 e87efa28dabab354c69201b904515d06cdc8bb25c78d8ccc069a7891956beb2b --readme
```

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

Post-publication documentation and evidence commits do not modify immutable published archives on `mooncakes.io`; any future code release must publish under a new version.
