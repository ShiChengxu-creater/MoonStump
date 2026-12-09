# Scale, Memory, and Paired Performance Measurements

Measured on `Windows 11`, `moon 0.1.20260920`, `moonc v0.10.14+7d59c7ec9`, `Node v26.14.0`, `Python 3.13`.

## 1. Differential Accuracy Against Independent NumPy & Upstream STUMPY

Reproduced via `python tools/reference.py --target <wasm-gc|js|native>` and `python tools/stumpy_verify.py`:

| Verification Case | Dataset / Condition | Max Absolute Discrepancy |
| --- | --- | --- |
| **C1** `distance_profile` (`MASS`) | `1e8` DC offset + `NaN` gap + flat plateau | `1.55e-08` |
| **C2/C3** `stump` Self-Join + Motifs/Discords | NOAA Mauna Loa Weekly $\text{CO}_2$ ($n = 520, m = 52$, 59 `NaN`s) | `2.24e-14` (vs NumPy) / `3.23e-11` (vs `stumpy 1.14.1`) |
| **C2** `stump_ab` Cross-Series AB-Join | NOAA El Niño SST 1950–1979 vs 1980–2010 ($360 \times 372, m = 12$) | `6.34e-14` (vs NumPy) / `1.91e-13` (vs `stumpy 1.14.1`) |
| **C4** `Stumpi` Online Streaming (`egress = false` & `true`) | NOAA El Niño SST 180-month stream ($m = 12$) | `2.03e-14` |
| **C5** `fluss` Corrected Arc Crossings | SIDC Yearly Sunspots 1700–2008 ($n = 309, m = 11$) | `0.0` (cut year `1917`) |

All 3 deliberate output-corruption negative checks (perturbed profile distance, perturbed nearest-neighbor index, perturbed `CAC` curve) are caught as expected.

## 2. Paired Before/After Optimization Comparison (Issue #3 vs Baseline `64d48c7`)

Two compatible optimizations were introduced after initial verification:
1. **Correlation-tracked MPX hot loops (`stump`, `stump_ab`)**: Tracks maximum clamped correlation inside the $O(l^2)$ diagonal loops (deferring all `sqrt` calls and global `min(left, right)` merges to an $O(l)$ final pass) and hoists internal stat-array references.
2. **Zero-allocation in-place sliding window (`Stumpi::update(egress = true)`)**: Reuses pre-allocated scratch covariance buffers and shifts active buffers in-place instead of allocating 13 new arrays per sample.

Reproduced via `python tools/compare_performance.py --baseline 64d48c7 --repeats 3` (each run spawns a fresh Node.js CLI process; OS peak memory samples `PeakWorkingSetSize` every `10 ms` and includes the Node.js runtime):

| Workload | Baseline `64d48c7` Median (s) | Optimized Median (s) | Baseline / Optimized Peak RSS (MiB) | Output Diff vs Baseline |
| --- | ---: | ---: | ---: | --- |
| `co2_self_join` ($n=520, m=52$) | `0.0991` | `0.0993` | `50.94 / 52.07` | `3.73e-14` (TwoSum ULP refinement) |
| `elnino_stumpi_egress` (240 steps) | `0.0990` | `0.0992` | `50.99 / 50.40` | `4.31e-14` (TwoSum ULP refinement) |
| `batch_4096_m32` (8,227,596 pairs) | `0.4155` | **`0.3074` (-26.0%)** | `56.80 / 58.89` | **`0.0` (`byte_identical: true`)** |
| `stumpi_egress_250w_750s` (750 steps) | `0.1417` | `0.1417` | `56.75 / 55.39` | `5.13e-13` (TwoSum ULP refinement) |

Small workloads (`< 0.15 s`) remain dominated by Node.js process startup (~`0.08 s`, ~`50 MiB`), so wall-time gains appear primarily on compute-bound inputs (`batch_4096_m32`: `0.4155 s` → `0.3074 s`), while zero-allocation sliding egress modestly lowers peak working set on longer streaming runs (`56.75` → `55.39 MiB`).

## 3. Bounded End-to-End Node CLI Scale & Memory Profile (3 Repeats)

Reproduced via `python tools/benchmark.py --sizes 256,1024,4096 --repeats 3 --include-stream`:

| Workload | Series Length $n$ | Window $m$ | Evaluated Pairs | Median Wall Time (s) | Min / Max (s) | Peak RSS (MiB) |
| --- | ---: | ---: | ---: | ---: | ---: | ---: |
| `stump_256` | `256` | `32` | `23,436` | `0.0892` | `0.0788 / 0.0904` | `50.91` |
| `stump_1024` | `1,024` | `32` | `484,620` | `0.1104` | `0.1088 / 0.1109` | `53.09` |
| `stump_4096` | `4,096` | `32` | `8,227,596` | `0.3216` | `0.2991 / 0.3524` | `67.82` |
| `stumpi_egress_200w_400s` | `600` | `24` | `70,400` | `0.1201` | `0.1199 / 0.1332` | `54.89` |
