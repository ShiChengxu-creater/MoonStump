# Changelog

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
