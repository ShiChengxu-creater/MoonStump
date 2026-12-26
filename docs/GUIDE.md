# MoonStump Developer Integration & Parameter Selection Guide

This practical guide helps MoonBit developers integrate `ShiChengxu/moonstump` into telemetry monitors, scientific pipelines, and browser/edge apps, choose parameters cleanly, and avoid common Matrix Profile pitfalls.

---

## 1. Quick API Decision Matrix

| What You Have | What You Want | API Entry Point |
| --- | --- | --- |
| One short pattern `query` + one long `series` | Find the closest Z-normalized matches of `query` | `distance_profile(query, series)` (`MASS`) |
| One continuous series `T` | Find unknown repeating shapes (**Motifs**) or weird shapes (**Discords**) | `stump(T, m)` → `top_motifs` / `top_discords` |
| Two series `A` (baseline) and `B` (new batch) | Find shapes in `A` appearing in `B` (and vice versa), no exclusion zone | `stump_ab(A, B, m)` |
| Live sample-by-sample stream | Real-time causal anomaly score with bounded memory (`egress = true`) or growing history (`egress = false`) | `Stumpi::new(warmup, m, egress=true)` → `update(x)` |
| Computed Matrix Profile index `mp.index()` | Detect where periodic waveform / operating regime switches | `mp.fluss(num_regimes, excl_factor=...)` |
| External pipeline / Node.js / shell automation | Run any of the 5 modes via bounded JSON | `@exchange.execute_json` or `node tools/moonstump.mjs` |

---

## 2. Choosing Parameters

### 2.1 Window Size `m` (`window_size`)

`m` is the **only domain parameter** required by Matrix Profile algorithms (must satisfy `3 <= m <= series.length()`):

- **Rule of thumb**: Set `m` to roughly **one full physical cycle** of the phenomenon you care about:
  - Weekly atmospheric/seasonal data → `m = 52` (1 year; see `examples/co2_monitoring`);
  - Monthly climatology or business data → `m = 12` (1 year; see `examples/elnino_stream`);
  - Hourly IoT/server metrics → `m = 24` (1 day) or `m = 168` (1 week);
  - Yearly solar cycles → `m = 11` (Schwabe cycle; see `examples/sunspots_regime`).
- **Sensitivity**: Matrix Profile is famously insensitive to small perturbations around the true period (e.g., `m = 48` vs `m = 52` on weekly seasonal data finds the same annual motifs). Avoid making `m` larger than ~1/4 of the series length if you expect multiple non-overlapping motifs or regime segments.

### 2.2 Exclusion Zone (`exclusion_zone`)

- Defaults to `ceil(m / 4)` (`(m + 3) / 4`), matching `STUMPY` conventions so a subsequence cannot trivially match itself shifted by 1–2 indices.
- Override via `StumpConfig::new(exclusion_zone=Some(ez))` only when you explicitly want tighter separation (`ez = 0` disables trivial-match masking) or wider non-overlap in `top_motifs` / `top_discords`.
- `stump_ab` never applies an exclusion zone because `A` and `B` are distinct series.

### 2.3 Flat-Subsequence Threshold (`sigma_threshold`)

- Defaults to `1.0e-7`. Windows whose standard deviation satisfies $\sigma \le \text{sigma\_threshold}$ are classified as **flat** rather than normalizing floating-point noise into artificial waveforms.
- **When to adjust**: If your signal legitimately varies at tiny physical amplitudes (e.g., micro-volt readings around `1e-5`), either rescale the input to $O(1)$ or lower `sigma_threshold` (for example `StumpConfig::new(sigma_threshold=1.0e-9)`).
- **Deterministic distance convention**:
  - Two valid flat windows → distance `0.0` (identical flat shape);
  - One flat window vs one non-flat window → distance `sqrt(m)` (matching `STUMPY`).

### 2.4 Pre-Allocation Budgets (`StumpConfig`)

Every entry point validates budgets **before allocating arrays or mutating streaming state**:

| Field | Default | Sizing Formula |
| --- | ---: | --- |
| `max_series_length` | `100,000` | Input `series.length()` |
| `max_pair_evaluations` (`Int64`) | `200,000,000L` | Self-join: $\frac{(l - ez - 1)(l - ez)}{2}$ where $l = n - m + 1$; AB-join: $l_a \times l_b$ |
| `max_history_windows` | `100,000` | Active window count $l$ in `Stumpi` |

For `n = 16,384, m = 32`, planned pairs are `133,699,666` (comfortably below the default `200,000,000L` budget). For longer batch series (`n > 20,000`), either increase `max_pair_evaluations` explicitly or switch to bounded sliding-window streaming with `Stumpi::new(..., egress=true)`.

---

## 3. Handling Real-World Telemetry (`NaN`, DC Offsets, Extreme Scales)

- **Why `MoonStump` does NOT auto-impute `NaN` / `±Infinity`**:
  - Linear interpolation across sensor dropouts fabricates straight ramps that look like artificial shape anomalies (`top_discords`) or false regime shifts (`fluss`).
  - Instead, `MoonStump` isolates non-finite samples strictly to the `m` windows overlapping them (`profile[i] = +Infinity`, `index[i] = -1`), and `top_discords` automatically skips those slots while reporting `skipped_invalid()`.
  - If your domain genuinely requires gap-filling, apply your chosen domain imputation *before* passing the `Array[Double]` to `MoonStump`.
- **Large DC offsets & extreme scales**:
  - `SeriesStats::prepare` uses anchored chunked Chan-Welford moments with Knuth `TwoSum` double-double means, preserving precision under `1e8`–`1e9` DC offsets (e.g., Unix-timestamp-like baselines or ppm telemetry) and recovering cleanly immediately after `1e11` outlier spikes.
  - Since `0.1.1`, extreme-magnitude finite series (up to `±1e200`) automatically trigger scale-normalized fallback statistics and correlation, preventing `Inf/Inf = NaN` leakage.

---

## 4. Online Streaming (`Stumpi`) Best Practices

1. **Use `latest_left_distance()` for real-time alerting**:
   - The global `profile` compares against both past and future windows; the causal **`left_profile` / `latest_left_distance()`** compares only against past windows (`j < i - ez`), guaranteeing zero future information leakage.
2. **Choose `egress = true` for unbounded / 24x7 streams**:
   - `egress = true` shifts all internal buffers in-place with zero per-step heap allocations, automatically repairs any active slot whose previous left nearest neighbor was evicted, and periodically re-anchors covariances every 256 steps to prevent long-horizon floating-point drift.
   - Size the warm-up buffer to cover **3–10 full normal cycles** (e.g., 520 weeks = 10 years for `m = 52` in `examples/co2_monitoring`, or 48 months = 4 years for `m = 12` in `examples/elnino_stream`).
3. **Transactional error handling**:
   - If `Stumpi::update` raises `BudgetExceeded`, the internal buffer, profile arrays, `step_count`, and `evaluated_pairs` remain byte-for-byte identical to before the rejected call.

---

## 5. Regime Segmentation (`fluss`) Tips

- **Morphological vs level shifts**: Because Z-normalized Euclidean distance removes per-window mean and standard deviation, `fluss` detects **shape / waveform / dynamical regime transitions** (such as waveform asymmetry shifts in sunspot cycles or seasonal breathing changes), rather than pure constant additive step offsets.
- **`excl_factor` sizing**: `fluss` masks `subseq_len * excl_factor` slots at both series ends and around each discovered cut. For shorter series (`l < 15 * m`), lower `excl_factor` from the default `5` to `2` or `3` so valid candidate cuts are not completely masked out (if candidates run out, `stop_reason()` cleanly reports `ExhaustedCandidates`).
- **Custom baselines**: Pass `custom_iac=Some(arr)` to plug in an external empirical Ideal Arc Curve (e.g., upstream `stumpy.floss._iac`) directly.

---

## 6. Integrating with Upstream MoonBit Data Pipelines

`MoonStump` operates directly on standard `Array[Double]` slices with zero FFI or third-party runtime dependencies:

```text
CSV / Arrow / MoonFrame column (Array[Double])
  │
  ├─► @stump.SeriesStats::prepare(col, m)     // data quality & NaN/flat audit
  ├─► @stump.stump(col, m)                    // batch profile (global / left / right)
  │     ├─► @stump.top_motifs(mp, col, k)     // repeating cycle discovery
  │     ├─► @stump.top_discords(mp, k)        // shape anomaly ranking
  │     └─► mp.fluss(num_regimes)             // waveform regime cuts
  └─► @stump.Stumpi::new(col, m, egress=true) // real-time rolling anomaly stream
```

## 7. FAQ

- **Q: Why do two exact affine copies sometimes report distance `~1e-8` instead of `0.0`?**
  - Because $d = \sqrt{2m(1 - \rho)}$ has infinite derivative at $\rho = 1$: a single 1-ULP (`2.22e-16`) floating-point rounding in $\rho$ maps to $\sqrt{2m \cdot 2.22 \times 10^{-16}} \approx 4 \times 10^{-8}$. Non-zero distances agree with exact brute-force NumPy references to `< 1e-13`. Since `0.1.1`, `top_motifs` applies a `1e-7` floor when `partner_d == 0.0` so exact affine occurrences with 1-ULP rounding are not dropped.
- **Q: Which MoonBit target should I deploy on?**
  - All three targets (`native`, `wasm-gc`, `js`) produce **byte-identical** JSON outputs on verified workloads (`tools/parity_bench.py`). Use **`native`** for highest throughput and lowest memory footprint (`< 10 MiB` RSS), **`wasm-gc`** for sandboxed portable edge/plugin runtimes, and **`js`** for direct browser / Node.js integration.
- **Q: Are all output arrays safe to mutate?**
  - Yes. Every accessor (`profile()`, `index()`, `distances()`, `buffer()`, `cac()`, etc.) returns a detached copy and never aliases internal state.
