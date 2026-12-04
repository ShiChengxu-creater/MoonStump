# Real-World Public-Domain Benchmark Datasets

All real-world fixtures in `fixtures/real/` are deterministically extracted via `python tools/prepare_datasets.py` from `statsmodels.datasets` (`0.14.4`), with explicit **Public Domain** provenance and recorded SHA-256 checksums (`fixtures/real/manifest.json`).

| Fixture File | Observational Series | Length / Window | Real-World Phenomena & Acceptance Coverage |
| --- | --- | --- | --- |
| `co2_weekly.json` | NOAA Mauna Loa Weekly Atmospheric $\text{CO}_2$ (1958–1968 slice) | $n = 520$, $m = 52$ (59 real `NaN` sensor dropouts) | Validates `NaN` window isolation (`+Infinity` profile, `skipped_invalid` in discords), 52-week seasonal breathing motifs under rising secular trend, and `1e8` DC-offset cancellation immunity |
| `elnino_sst.json` | NOAA Tropical Pacific Monthly Sea Surface Temperatures (1950–2010) | $n = 732$, $m = 12$ (two 30-year slices for `AB-Join`) | Validates `top_discords` on historic 1982–83 / 1997–98 Super El Niño anomalies, cross-decade `stump_ab`, and `Stumpi` online streaming (`egress = false` and `egress = true` sliding window) |
| `regime_benchmarks.json` | Aswan River Nile Annual Flow (1871–1970) & SIDC Yearly Sunspots (1700–2008) | Nile $n = 100, m = 10$; Sunspots $n = 309, m = 11$ | Validates `fluss` Corrected Arc Crossings semantic regime segmentation on the classic 1898 Aswan Dam hydrological shift and the 1795–1825 Dalton solar minimum |

## Portable Runnable Examples

- `moon run examples/co2_seasonality --target js`
- `moon run examples/elnino_stream --target js`
- `moon run examples/sunspots_regime --target js`

Note: Because Z-normalized Euclidean distance removes per-window mean and scale, `fluss` specifically detects morphological and dynamical regime changes (such as the 20th-century Modern Solar Maximum waveform shift in `sunspots`) rather than pure constant additive level shifts.
