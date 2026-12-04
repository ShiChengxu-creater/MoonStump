# Scale and Differential Accuracy Measurements

Measured on 2026-12-04 (`Windows 11`, `moon 0.1.20260920`, `moonc v0.10.14+7d59c7ec9`, `Node v26.14.0`, `Python 3.13`).

## 1. Differential Accuracy Against Independent NumPy Brute-Force Reference

Reproduced via `python tools/reference.py --target js` (also executed on `wasm-gc` and `native` in `tools/verify.py`):

| Verification Case | Dataset / Condition | Max Absolute Discrepancy |
| --- | --- | --- |
| **C1** `distance_profile` (`MASS`) | `1e8` DC offset + `NaN` gap + flat plateau | `1.55e-08` |
| **C2/C3** `stump` Self-Join + Motifs/Discords | NOAA Mauna Loa Weekly $\text{CO}_2$ ($n = 520, m = 52$, 59 `NaN`s) | `3.55e-14` |
| **C2** `stump_ab` Cross-Series AB-Join | NOAA El Niño SST 1950–1979 vs 1980–2010 ($360 \times 372, m = 12$) | `7.29e-14` |
| **C4** `Stumpi` Online Streaming (`egress = false` & `true`) | NOAA El Niño SST 180-month stream ($m = 12$) | `6.12e-14` |
| **C5** `fluss` Corrected Arc Crossings | SIDC Yearly Sunspots 1700–2008 ($n = 309, m = 11$) | `0.0` (cut year `1917`) |

All 3 deliberate output-corruption negative checks (perturbed profile distance, perturbed nearest-neighbor index, perturbed `CAC` curve) were caught as expected.

## 2. End-to-End Node CLI Scale Timings (`m = 32`, 3 Repeats)

Reproduced via `python tools/benchmark.py --sizes 256,1024,4096 --repeats 3` (timings include Node.js process startup, JSON file read, `stump` + `top_motifs` + `top_discords`, and JSON serialization):

| Series Length $n$ | Window $m$ | Evaluated Window Pairs | Median Wall Time (s) | Min / Max (s) |
| --- | --- | --- | --- | --- |
| `256` | `32` | `23,436` | `0.0658` | `0.0650 / 0.0794` |
| `1,024` | `32` | `484,620` | `0.0927` | `0.0908 / 0.1032` |
| `4,096` | `32` | `8,227,596` | `0.4355` | `0.4328 / 0.4376` |
