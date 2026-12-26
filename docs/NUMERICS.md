# Numerical Stability, Edge Semantics, and Resource Contracts

## 1. Anchored Chunked Chan-Welford Sliding Moments

Textbook single-pass sliding variance $\frac{1}{m}\sum x^2 - \bar{x}^2$ suffers catastrophic floating-point cancellation on large-offset telemetry (e.g., `1e8 + sin(t)`) and retains rounding residue after sliding past extreme spikes (`1e12` followed by a constant plateau).

`SeriesStats::prepare` partitions each contiguous finite segment into blocks of size $m$:
1. Each block computes forward prefix Welford moments anchored at `series[block_start]` and backward suffix Welford moments anchored at `series[block_end - 1]`.
2. Any window `[u, u + m)` either coincides with a single block or straddles exactly one block boundary `split`, where the two sub-aggregates are merged via Chan's parallel variance formula in $O(1)$ time.

This guarantees:
- **Strict $O(n)$ preprocessing time** independent of window length $m$;
- **Non-negative variance by construction** with 53-bit mantissa precision preserved on local variations even at `1e9` DC offsets;
- **Compensated double-double window means** via Knuth's error-free `TwoSum` transformation `(means, means_lo)`, preventing 27-bit truncation of the window mean when `anchor` is $O(10^8)$–$O(10^{12})$;
- **Scale-normalized overflow fallback**: For extreme-magnitude finite inputs (e.g. `±1e200`) where unscaled `delta * delta2` or `m * sigma_i * sigma_j` would overflow IEEE-754 `Double`, `SeriesStats`, `distance_profile`, `stump`, `stump_ab`, and `Stumpi` automatically fall back to max-abs-scaled Welford statistics and direct scale-normalized correlation, preventing `Inf/Inf = NaN` leakage.
- **Zero spike contamination** across block boundaries.

## 2. Non-Finite Isolation and Flat-Window Conventions

- **Non-finite isolation**: Any subsequence overlapping `NaN` or `±Infinity` is marked `valid[i] = false`, receives profile distance `+Infinity` (`null` in JSON) and nearest-neighbor index `-1`, and is skipped during `top_discords` (`skipped_invalid`) so sensor dropouts are never misclassified as shape anomalies.
- **Flat subsequences**: Windows with $\sigma_i \le \varepsilon_{\text{flat}}$ (default `1e-7`) are marked flat (`flat[i] = true`). Following STUMPY semantics:
  - Two valid flat windows have Z-normalized Euclidean distance `0.0`;
  - One valid flat window and one valid non-flat window have distance $\sqrt{m}$.

## 3. MPX Diagonal Covariance Recurrence & Conditioning Near $\rho = 1$

For non-flat valid windows, `stump` and `stump_ab` advance centered cross-covariance along lag diagonals in $O(1)$ via the Mueller/Zhu MPX identity:

$$c(i + 1, j + 1) = c(i, j) + \frac{t_{i+m} - t_i}{2}\big((s_{j+m} - \nu_{j+1}) + (s_j - \nu_j)\big) + \frac{s_{j+m} - s_j}{2}\big((t_{i+m} - \mu_{i+1}) + (t_i - \mu_i)\big)$$

Diagonals re-anchor with a direct centered inner product every 256 steps (in both batch `stump`/`stump_ab` and online `Stumpi::update`), immediately after any `NaN` or flat window, **and dynamically whenever the step condition number $\kappa = (|c_{\text{old}}| + |t_1| + |t_2|) / (m \sigma_i \sigma_j) > 64$ or any intermediate becomes non-finite** (preventing catastrophic cancellation when sliding out of an isolated `1e11` outlier spike or extreme `1e200` values). Furthermore, `dg` uses the compensated window mean `(x - mean_hi) - mean_lo` so first-order mean rounding errors do not leak into the MPX update under `1e8+` DC offsets (a defect caught and prevented by `stress_test.mbt`). Note that near exact colinearity ($\rho \to 1$), the derivative of $d = \sqrt{2m(1 - \rho)}$ diverges, so a 1-ULP ($2.22 \times 10^{-16}$) difference in $\rho$ corresponds to $\sqrt{2m \cdot \varepsilon_{\text{mach}}} \approx 10^{-8}$ in Euclidean distance, whereas away from zero ($d > 10^{-3}$) agreement with direct brute-force evaluation holds to $< 10^{-13}$.

## 4. Pre-Allocation Resource Budgets

| Budget Parameter | Default | Enforcement Point |
| --- | --- | --- |
| CLI file input size | `16 MiB` | `tools/moonstump.mjs` stream reader & `exchange::execute_json` UTF-8 byte counter |
| JSON nesting depth | `16` | `exchange::execute_json` lexical pre-scan |
| `max_series_length` | `100,000` | `StumpConfig::check_series_budget` before allocating window buffers |
| `max_pair_evaluations` | `200,000,000` (`Int64`) | Checked in 64-bit integer arithmetic before `distance_profile`, `stump`, `stump_ab`, and `Stumpi::update` |
| `max_history_windows` | `100,000` | Checked in `Stumpi::new` and before mutating state in `Stumpi::update` |
