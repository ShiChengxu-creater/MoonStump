# Changelog

## 0.1.0 (2026-12-04)

- Add `StumpConfig`, `StumpError`, and `StopReason` with pre-allocation 64-bit pair-evaluation and history-window budgets.
- Add `SeriesStats::prepare` using anchored chunked Chan-Welford $O(n)$ sliding moments with `1e9` DC-offset immunity, zero spike contamination, and `NaN` window isolation.
- Add `distance_profile` (`MASS`) exact Z-normalized query distance profile with deterministic flat-window (`0.0` / `sqrt(m)`) conventions.
- Add `stump` (MPX diagonal recurrence batch Self-Join outputting global, causal left, and right Matrix Profiles) and `stump_ab` (bidirectional cross-series AB-Join).
- Add `top_motifs` and `top_discords` with exclusion-zone masking, `skipped_invalid` reporting, and explicit `ExhaustedCandidates` termination.
- Add `Stumpi` online incremental streaming supporting both growing history (`egress = false`) and fixed-capacity sliding windows (`egress = true`) with evicted-reference repair and snapshot-preserving error handling.
- Add `fluss` semantic regime segmentation using $O(l)$ prefix-difference Corrected Arc Crossings (`CAC`) and optional `custom_iac` baseline support.
- Add `ShiChengxu/moonstump/exchange` JSON job runner, Node.js file CLI (`tools/moonstump.mjs`), three public-domain real-dataset examples (`co2_seasonality`, `elnino_stream`, `sunspots_regime`), independent NumPy + upstream `STUMPY` differential verifiers, and `git archive` / `moon package` ZIP external consumer tests.
