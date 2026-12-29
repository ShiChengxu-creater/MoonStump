# Final-Review Scope, Evidence, and Reproduction

Prepared 2026-12-10 and updated 2026-12-29 (`0.2.0` — MoonBit `1.0.0-rc3` compatibility & `--release` test release) for the December 2026 MoonBit Hackathon final acceptance of **`MoonStump`** (`ShiChengxu/moonstump`).

## 1. Delivered Scope and Explicit Non-Goals

`MoonStump` implements the complete declared one-dimensional continuous time-series Matrix Profile core in pure MoonBit with zero external runtime FFI dependencies across `wasm-gc`, `js`, and `native`:

- **C1 — Cancellation-Safe Sliding Statistics & Query Distance Profile (`SeriesStats`, `distance_profile`)**: Anchored chunked Chan-Welford $O(n)$ sliding moments with Knuth `TwoSum` compensated double-double window means (`1e8`–`1e9` DC-offset immunity and zero spike-exit contamination), strict `NaN`/`±Infinity` window isolation, and deterministic flat-window conventions (`0.0` for flat-vs-flat, $\sqrt{m}$ for flat-vs-non-flat).
- **C2 — Batch Self-Join & Cross-Series AB-Join (`stump`, `stump_ab`)**: FFT-free MPX diagonal centered cross-covariance recurrence with dynamic condition-number re-anchoring ($\kappa > 64$) and correlation-tracked hot loops, outputting global, causal left, and right self-join profiles as well as asymmetric bidirectional AB-joins.
- **C3 — Exclusion-Zone Motif & Discord Mining (`top_motifs`, `top_discords`)**: Non-overlapping Top-K motif groups and Top-K shape anomalies skipping `NaN`-invalidated windows (`skipped_invalid`) with explicit `StopReason` (`TargetKReached` vs `ExhaustedCandidates`).
- **C4 — Online Incremental Streaming (`Stumpi`)**: Real-time $O(l)$ append updates supporting both growing history (`egress = false`) and zero-allocation in-place fixed-capacity sliding windows (`egress = true`) with evicted nearest-neighbor repair and snapshot-preserving transactional budget enforcement.
- **C5 — Semantic Regime Segmentation (`fluss`)**: $O(l)$ prefix-difference Corrected Arc Crossings (`CAC`) with exact combinatorial parabolic baseline plus optional `custom_iac`.
- **C6 — JSON Exchange Protocol, CLI, Real-Dataset Examples, and Multi-Backend Packaging**: `ShiChengxu/moonstump/exchange` (`moonstump/1`), thin Node.js file adapter (`tools/moonstump.mjs`), three portable real-dataset examples, and clean `moon package` distribution.

**Explicit Non-Goals (Not Part of `0.2.0`)**: Multi-dimensional `mstump`, pan-matrix profiles across varying window lengths, DTW, GPU/multithreaded execution, deep-learning forecasting, GUI front-ends, and automatic `NaN` imputation. Formal contest proposals and organizer correspondence are maintained outside this public repository.

## 2. Deliverables and Verification Matrix

| Deliverable | Verification / Inspection Artifact |
| --- | --- |
| Pure MoonBit core & public error/budget contracts | Root `.mbt` files (`types`, `stats`, `mass`, `stump`, `stump_ab`, `mining`, `stumpi`, `fluss`), `pkg.generated.mbti`; zero external runtime dependencies |
| Core, stress, ownership & exchange tests | 25 tests per target (`wasm-gc`, `js`, `native`) in both debug and `--release` modes under `--deny-warn` (`moonc v1.0.0-rc3+59b6157b9`), including `stress_test.mbt` (seeded pathologies, `1e8` DC offset, `1e11` spike exit, `±1e200` extreme scale, 600-step periodic re-anchor streaming, snapshot preservation, output ownership) and `exchange/job_test.mbt` |
| Four portable real-dataset examples + scale bench | `examples/co2_seasonality` (5-yr CO2 + `1e8` DC check), `examples/co2_monitoring` (complete 43-yr 2,284-week CO2 end-to-end streaming + 3-regime FLUSS), `examples/elnino_stream` (NOAA Pacific SST), `examples/sunspots_regime` (SIDC Sunspots), plus `examples/scale_bench`; exact outputs verified by `tools/verify.py` on all 3 targets |
| Independent & upstream reference oracles | `tools/reference.py` (independent NumPy brute-force oracle + 3 deliberate output-corruption negative checks) and `tools/stumpy_verify.py` (upstream `stumpy 1.14.1` differential check) |
| External package & README consumers | `tools/consumer.py` (`git archive` snapshot + actual `moon package` ZIP, 6 tests per target across all 3 targets) and `tools/readme_check.py` (compiles and executes both `README.md` fenced `moonbit` blocks) |
| CLI host & release boundary audit | `tools/cli_check.py` (13 Unicode/space path, 16 MiB cap, nesting depth, `wx` no-overwrite, exit code checks) and `tools/release_check.py` (3 deterministic committed real-data CLI jobs in `examples/data/` + 21 invalid-job rejections) |
| Cross-backend parity & 4K–16K throughput benchmarks | [SCALE.md](SCALE.md), `tools/parity_bench.py` + `examples/scale_bench` (byte-identical `--release` outputs across `native`, `wasm-gc`, and `js` up to `n = 16,384` / `133.57M` pairs; `native` sustains `86.10 M pairs/s` in `1.55 s` under `9.60 MiB` RSS), `tools/benchmark.py`, and `tools/compare_performance.py` |
| Developer onboarding guide | [GUIDE.md](GUIDE.md) (API decision matrix, parameter & budget sizing, `NaN`/flat-window conventions, streaming `egress` best practices, upstream `Array[Double]` pipeline integration, and FAQ) |
| Continuous Integration | `.github/workflows/ci.yml`: Linux `native`, `js` (including `stumpy_verify.py`, `parity_bench.py`, `release_check.py`, `benchmark.py`, `compare_performance.py --smoke`), `wasm-gc`, and Windows `native` (including `cli_check.py`, `release_check.py`, `compare_performance.py --smoke`) |
| Registry release verification | [REGISTRY_RELEASE.md](REGISTRY_RELEASE.md) and `tools/registry_consumer.py` (standalone directory with no `moon.work`, `moon view` checksum check, LF-normalized production source diff, 3-target consumer + README verification) |
| Licensing & provenance | Apache-2.0 (`LICENSE`), public-domain dataset manifest (`fixtures/real/manifest.json`), [THIRD_PARTY.md](../THIRD_PARTY.md), [AI_USAGE.md](../AI_USAGE.md) |

## 3. Reproduction Commands

Use MoonBit `moonc >= 1.0.0-rc3` (verified on `moonc v1.0.0-rc3+59b6157b9`, `moon 0.1.20261218`), Python `3.12+`, and Node `22+`. Native Windows builds require an MSVC x64 toolchain. Run from a clean Git checkout:

```sh
python -m pip install -r requirements-dev.txt
python tools/verify.py --target wasm-gc
python tools/verify.py --target js
python tools/verify.py --target native
python -m pip install -r requirements-reference.txt
python tools/stumpy_verify.py
python tools/parity_bench.py --scale-sizes 4096,8192,16384 --repeats 3
python tools/benchmark.py --sizes 256,1024,4096 --repeats 3 --include-stream
python tools/compare_performance.py --baseline 64d48c7 --repeats 3
```

Every verification script writes machine-readable JSON reports under ignored `artifacts/`; check `source_commit` and `source_dirty` before citing local artifacts.

## 4. Known Numerical and Measurement Caveats

- **Zero-distance conditioning**: Near perfect linear correlation ($\rho \to 1$), $\sqrt{2m(1-\rho)}$ has infinite derivative at $\rho = 1$, amplifying a 1-ULP ($\approx 2.22 \times 10^{-16}$) rounding difference to $\sim 4 \times 10^{-8}$ in Euclidean distance; non-zero distances agree with exact NumPy references to `< 1e-13` (see [NUMERICS.md](NUMERICS.md)).
- **Scope of stress tests**: `stress_test.mbt` verifies targeted numerical pathologies, budget rejections, output-array ownership, and 120-step streaming parity against batch `stump`; it is empirical regression testing rather than a formal proof over all IEEE-754 inputs.
- **Process timing and memory counters**: `tools/benchmark.py` and `tools/compare_performance.py` spawn fresh Node.js CLI processes and sample OS counters (`PeakWorkingSetSize` on Windows, `/proc/<pid>/status` `VmHWM` on Linux) every `10 ms`. Measurements are lower bounds of process peak memory including Node.js startup (~`0.08 s`, ~`50 MiB`), not isolated algorithm-only heap allocations.
- **CLI file safety**: `tools/moonstump.mjs` rejects invalid jobs before opening `--out` and opens `--out` with exclusive `wx` flags to avoid overwriting existing files; this prevents partial output on rejected jobs without claiming OS/disk crash atomicity.

## 5. Publication and Final Submission Status

- **Published `0.2.0` release (latest — MoonBit `1.0.0-rc3` compatibility & `--release` tests)**: [`ShiChengxu/moonstump@0.2.0`](https://mooncakes.io/docs/ShiChengxu/moonstump@0.2.0) ([GitHub Release `v0.2.0`](https://github.com/ShiChengxu-creater/MoonStump/releases/tag/v0.2.0)) was published from commit [`6c07dacde8c33dad8c28b40a8e9f9680b45dc72b`](https://github.com/ShiChengxu-creater/MoonStump/tree/6c07dacde8c33dad8c28b40a8e9f9680b45dc72b) (`Server status: 200 OK`, archive SHA-256 `1e050688e009dae20185352411f7df841c858af6e8c5681b9989515603963b3e`) after all four jobs of [CI 52535111682](https://github.com/ShiChengxu-creater/MoonStump/actions/runs/52535111682) passed on that exact commit under `moonc v1.0.0-rc3+59b6157b9`. Fresh standalone `js`, `wasm-gc`, and Windows `native`/MSVC registry consumers passed `6/6` tests per target, all `15` non-test `.mbt` production files matched `6c07dac` after LF normalization, and both `README.md` test blocks passed against `0.2.0` ([registry-0.2.0.json](evidence/registry-0.2.0.json)).
- **Published `0.1.2` release (historical `moonc 0.10.14` baseline)**: [`ShiChengxu/moonstump@0.1.2`](https://mooncakes.io/docs/ShiChengxu/moonstump@0.1.2) ([GitHub Release `v0.1.2`](https://github.com/ShiChengxu-creater/MoonStump/releases/tag/v0.1.2)) was published from commit [`622e60a0297a1f493d5ef40211b4fd4fc4e75a2b`](https://github.com/ShiChengxu-creater/MoonStump/tree/622e60a0297a1f493d5ef40211b4fd4fc4e75a2b) (`Server status: 200 OK`, archive SHA-256 `8ced9d4324609fd28a8cbd1ef07f484d2166f345ebd5459fc0700abc1285c500`) after all four jobs of [CI 51913021923](https://github.com/ShiChengxu-creater/MoonStump/actions/runs/51913021923) passed on that exact commit ([registry-0.1.2.json](evidence/registry-0.1.2.json)).
- **Historical `0.1.1` & `0.1.0` releases**: [`0.1.1`](https://mooncakes.io/docs/ShiChengxu/moonstump@0.1.1) (`19bd4e1`, [CI 51909621503](https://github.com/ShiChengxu-creater/MoonStump/actions/runs/51909621503), [registry-0.1.1.json](evidence/registry-0.1.1.json)) and [`0.1.0`](https://mooncakes.io/docs/ShiChengxu/moonstump@0.1.0) (`9f876a7`, [CI 48354203439](https://github.com/ShiChengxu-creater/MoonStump/actions/runs/48354203439), [registry-0.1.0.json](evidence/registry-0.1.0.json)) remain archived with full verification receipts in [REGISTRY_RELEASE.md](REGISTRY_RELEASE.md).
- Post-publication documentation commits do not alter the immutable published `0.2.0` archive. Repository completion, CI status, Mooncakes package publication, and official contest acceptance are separate facts; no official acceptance result is implied by this document.
