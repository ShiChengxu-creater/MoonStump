# Real-World Public-Domain Benchmark Datasets

All real-world fixtures in `fixtures/real/` are deterministically extracted via `python tools/prepare_datasets.py` from `statsmodels.datasets` (`0.14.4`), with explicit **Public Domain** provenance and recorded SHA-256 checksums (`fixtures/real/manifest.json`).

| Fixture File | Observational Series | Length / Window | Real-World Phenomena & Acceptance Coverage |
| --- | --- | --- | --- |
| `co2_weekly.json` | NOAA Mauna Loa Weekly Atmospheric $\text{CO}_2$ (1958–1968 slice) | $n = 520$, $m = 52$ (59 real `NaN` sensor dropouts) | Validates `NaN` window isolation (`+Infinity` profile, `skipped_invalid` in discords), 52-week seasonal breathing motifs under rising secular trend, and `1e8` DC-offset cancellation immunity |
| `elnino_sst.json` | NOAA Tropical Pacific Monthly Sea Surface Temperatures (1950–2010) | $n = 732$, $m = 12$ (two 30-year slices for `AB-Join`) | Validates `top_discords` on historic 1982–83 / 1997–98 Super El Niño anomalies, cross-decade `stump_ab`, and `Stumpi` online streaming (`egress = false` and `egress = true` sliding window) |
| `regime_benchmarks.json` | Aswan River Nile Annual Flow (1871–1970) & SIDC Yearly Sunspots (1700–2008) | Nile $n = 100, m = 10$; Sunspots $n = 309, m = 11$ | Validates `fluss` Corrected Arc Crossings semantic regime segmentation on the classic 1898 Aswan Dam hydrological shift and the 1795–1825 Dalton solar minimum |

## Portable Runnable Examples

- `moon run examples/co2_seasonality --target js` — 260-week NOAA Mauna Loa CO2 slice with `1e8` DC-offset invariance check, `NaN` isolation, and motif/discord mining.
- `moon run examples/co2_monitoring --target js` — **Complete 43-year (2,284-week, 1958–2001) NOAA Mauna Loa CO2 record** running `SeriesStats` audit, 52-week `stump` motif/discord mining, 1,764-step rolling 10-year `Stumpi(egress=true)` monitoring (crossing six 256-step periodic re-anchor boundaries with batch parity audit), and 3-regime `fluss` segmentation.
- `moon run examples/elnino_stream --target js` — 108-month NOAA Pacific SST stream across the 1982–83 Super El Niño (`Stumpi` sliding `egress` + `stump_ab`).
- `moon run examples/sunspots_regime --target js` — 309-year SIDC yearly sunspots (`stump` + `fluss` semantic regime cut at 1917).
- `moon run examples/scale_bench --target native --release -- 4096 32` — Pure-compute multi-backend throughput & cross-target parity benchmark.

Note: Because Z-normalized Euclidean distance removes per-window mean and scale, `fluss` specifically detects morphological and dynamical regime changes (such as the 20th-century Modern Solar Maximum waveform shift in `sunspots`) rather than pure constant additive level shifts.
