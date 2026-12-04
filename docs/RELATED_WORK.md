# Ecosystem Deduplication and Related Work

Checked on 2026-12-04 across `mooncakes.io` and public GitHub MoonBit repositories (`language:MoonBit` and `moon.mod` / `moon.mod.json` queries for `matrix profile`, `stumpy`, `stump`, `stomp`, `mpx`, `fluss`, `motif`, `discord`, `subsequence`, `time series`, `changepoint`, `dsp`).

| Project | Scope & Capabilities | Relationship to `MoonStump` |
| --- | --- | --- |
| `Zy789kl/moon-change-point` | Point/distribution shift detectors (CUSUM, Page-Hinkley, Bayesian online changepoint, alert suppression) | Complementary: detects scalar mean/variance shifts, whereas `MoonStump` computes sliding subsequence Z-normalized Euclidean nearest-neighbor profiles for motif pairs, shape discords, AB-joins, and arc-curve segmentation |
| `2227057182/moonbit-dsp` | Radix-2 FFT/DCT, FIR/IIR filter design, windowing, spectral statistics | Complementary frequency-domain DSP toolkit; `MoonStump` uses FFT-free exact time-domain MPX recurrence supporting arbitrary window sizes, `NaN` gaps, flat-window semantics, and `Stumpi` sliding `egress` |
| `Hhsqoo/moon-frequency-sketch` / `cauchyQ/moon-sketch-kit` | Approximate frequency, cardinality, heavy-hitter, and quantile sketches | Disjoint: discrete event/distribution sketches vs continuous subsequence shape mining |
| `ihb2032/MoonFrame` / `shunge/arrow` | Columnar tables and Arrow/CSV/Parquet I/O | Upstream data containers whose numeric columns (`Array[Double]`) can be passed directly into `MoonStump` |
| `TDAmeritrade/stumpy` (Python, `BSD-3-Clause`) | Reference Python/Numba Matrix Profile library | Behavioral reference and optional CI differential oracle (`tools/stumpy_verify.py`); `MoonStump` is a clean-room pure MoonBit implementation with explicit error/budget contracts and zero Python/Numba runtime dependency |
