# Changelog

## 0.2.0 (2026-12-29)

- Upgrade full codebase, formatting (`moon fmt`), and generated interfaces (`.mbti`) to **MoonBit `moonc v1.0.0-rc3+59b6157b9`** (`moon 0.1.20261218`) with zero warnings under `--deny-warn` (Issue #9 / PR #10):
  - Replace deprecated `Int64::from_int(x)` (`[0020]`) with `x.to_int64()`.
  - Migrate trailing `} derive(...)` (`[0027]`) to leading `#derive(...)`.
  - Migrate all-private `pub struct Foo { priv ... }` (`[0102]`) to MoonBit 1.0 opaque `struct Foo { ... }` (exported as abstract `type Foo` with all public methods preserved).
  - Align integer and optional-argument syntax with `moonc 1.0.0-rc3` (`Int -> Int32`, `arg? -> arg~`).
- Add `moon test --target <target> --release --deny-warn` to `tools/check.py` so every backend (`wasm-gc`, `js`, `native`) is tested in both debug and `--release` modes.
- Upgrade `.github/workflows/ci.yml` to `moonbit-community/setup-moonbit` (`moonc >= 1.0.0-rc3`) on Ubuntu and Windows while preserving historical `64d48c7` baseline compatibility in `tools/compare_performance.py`.
- Cross-backend `--release` outputs remain 100% byte-identical (`0.0` diff, identical SHA-256 checksums) across `native`, `wasm-gc`, and `js`.

## 0.1.2 (2026-12-26)

- Add complete 43-year (2,284-week, 1958–2001, 59 real `NaN` dropouts) NOAA Mauna Loa CO2 monitoring example (`examples/co2_monitoring`) exercising `SeriesStats`, 52-week `stump` motifs/discords, 1,764-step rolling 10-year `Stumpi(egress=true)` monitoring (22,400 evicted repairs across six 256-step periodic re-anchors with batch parity audit), and 3-regime `fluss` segmentation across `wasm-gc`, `js`, and `native` (Issue #7 / PR #8).
- Add pure-compute multi-backend throughput benchmark (`examples/scale_bench`) and extend `tools/parity_bench.py` up to `n = 16,384, m = 32` (`133.57M` pairs): byte-identical outputs across `native`, `wasm-gc`, and `js`, with `native` sustaining `86.10 M pairs/s` (`1.55 s`, `9.60 MiB` peak RSS) — `2.66x` faster and `6.5x` lower peak memory than Node.js `js` (Issue #7 / PR #8).
- Add practical developer integration and parameter selection guide (`docs/GUIDE.md`) covering API decision matrix, `window_size`/`sigma_threshold`/`exclusion_zone`/`StumpConfig` budget sizing, `NaN` non-imputation rationale, streaming `egress` best practices, upstream `Array[Double]` integration, and FAQ (100% API-compatible with `0.1.0` and `0.1.1`).

## 0.1.1 (2026-12-26)

- Harden `fluss` index validation to reject negative indices `< -1` as `InvalidArgument`, reserving `-1` strictly as the invalid-window sentinel (Issue #5 / PR #6).
- Add max-abs scale-normalized Welford fallback statistics (`safe_window_stats_scaled`, `incoming_tail_stats_scaled`), scale-safe `direct_corr`, and finite correlation guards across `SeriesStats`, `distance_profile`, `stump`, `stump_ab`, and `Stumpi`, preventing `Inf/Inf = NaN` leakage on extreme-magnitude (`±1e200`) finite inputs (Issue #5 / PR #6).
- Add periodic 256-step covariance re-anchoring to `Stumpi::update` (`egress = false` and `egress = true`) for bounded long-horizon streaming drift, and report true cumulative `evaluated_pairs` in `Stumpi::snapshot()` (Issue #5 / PR #6).
- Apply a `1e-7` conditioning radius floor in `top_motifs` when `partner_d == 0.0` (capped by explicit `max_distance`) so exact affine occurrences with 1-ULP rounding under large DC offsets are retained (Issue #5 / PR #6).
- Expand core/stress/exchange tests from 21 to 25 per target (`wasm-gc`, `js`, `native`), expand CLI boundary audit to 21 invalid-job rejections, and add `tools/parity_bench.py` verifying byte-identical compiled `--release` JSON outputs across `native`, `wasm-gc`, and `js` in CI (100% API-compatible with `0.1.0`).

## 0.1.0 (2026-12-10)

- Add `StumpConfig`, `StumpError`, and `StopReason` with pre-allocation 64-bit pair-evaluation and history-window budgets.
- Add `SeriesStats::prepare` using anchored chunked Chan-Welford $O(n)$ sliding moments with Knuth `TwoSum` compensated double-double window means (`1e8`–`1e9` DC-offset immunity, zero spike-exit contamination, and strict `NaN` window isolation; Issue #1 / PR #2).
- Add `distance_profile` (`MASS`) exact Z-normalized query distance profile with deterministic flat-window (`0.0` / $\sqrt{m}$) conventions.
- Add `stump` (MPX diagonal recurrence batch Self-Join outputting global, causal left, and right Matrix Profiles) and `stump_ab` (bidirectional cross-series AB-Join) with dynamic condition-number re-anchoring ($\kappa > 64$) and correlation-tracked hot loops (`-26.0%` median wall time on `batch_4096_m32`; Issue #3 / PR #4).
- Add `top_motifs` and `top_discords` with exclusion-zone masking, `skipped_invalid` reporting, and explicit `ExhaustedCandidates` termination.
- Add `Stumpi` online incremental streaming supporting both growing history (`egress = false`) and zero-allocation in-place fixed-capacity sliding windows (`egress = true`) with evicted-reference repair and snapshot-preserving error handling (Issue #3 / PR #4).
- Add `fluss` semantic regime segmentation using $O(l)$ prefix-difference Corrected Arc Crossings (`CAC`) and optional `custom_iac` baseline support.
- Add `ShiChengxu/moonstump/exchange` JSON job runner (`moonstump/1`), thin Node.js file CLI (`tools/moonstump.mjs`), three public-domain real-dataset examples (`co2_seasonality`, `elnino_stream`, `sunspots_regime`) and matching CLI job fixtures (`examples/data/`).
- Add full verification suite: 21 core/stress/exchange tests per target (`wasm-gc`, `js`, `native`), independent NumPy + upstream `STUMPY` differential verifiers, `git archive` + `moon package` ZIP external consumers, 20-case release boundary audit (`tools/release_check.py`), OS peak RSS paired performance comparator (`tools/compare_performance.py`), and standalone registry consumer verifier (`tools/registry_consumer.py`).
