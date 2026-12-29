# MoonStump

[![MoonStump validation](https://github.com/ShiChengxu-creater/MoonStump/actions/workflows/ci.yml/badge.svg)](https://github.com/ShiChengxu-creater/MoonStump/actions/workflows/ci.yml)

**MoonStump** (`ShiChengxu/moonstump`) is a pure MoonBit foundational library for **Time-Series Matrix Profile** computation and subsequence data mining, running identically across `wasm-gc`, `js`, and `native` backends with zero external FFI dependencies.

Given one or two continuous numerical series and a subsequence window length `m`, `MoonStump` computes exact Z-normalized Euclidean nearest-neighbor profiles to power parameter-free **motif discovery**, **shape-anomaly (discord) detection**, **cross-series AB-joins**, **causal online streaming (`Stumpi` with bounded sliding `egress`)**, and **semantic regime segmentation (`FLUSS`)**.

## Core Capabilities

- **Cancellation-Safe Sliding Statistics (`SeriesStats`)**: Anchored chunked Chan-Welford `O(n)` moments with Knuth `TwoSum` compensated window means preserve precision under large DC offsets (e.g., `1e8 + sin(t)`) and prevent extreme spikes from contaminating subsequent flat plateaus, while isolating `NaN`/`±Infinity` gaps to overlapping windows only.
- **Query Distance Profile (`distance_profile`)**: Exact Z-normalized distance profile with deterministic flat-window conventions (`0.0` for flat-vs-flat, `sqrt(m)` for flat-vs-non-flat).
- **Batch Matrix Profile (`stump`, `stump_ab`)**: FFT-free MPX diagonal centered cross-covariance recurrence (`O(l^2)` time, `O(l)` memory) simultaneously yielding global, left (causal), and right self-join profiles as well as asymmetric bidirectional cross-series AB-joins.
- **Exclusion-Zone Motif & Discord Mining (`top_motifs`, `top_discords`)**: Non-overlapping Top-K motif groups and Top-K shape anomalies, automatically skipping `NaN`-invalidated windows (`skipped_invalid`) and reporting explicit `StopReason` (`TargetKReached` vs `ExhaustedCandidates`).
- **Online Incremental Streaming (`Stumpi`)**: Real-time `O(l)` append updates supporting both growing history (`egress = false`) and zero-allocation in-place fixed-capacity sliding windows (`egress = true`) with automatic repair of evicted nearest-neighbor references and transactional budget checks.
- **Semantic Regime Segmentation (`fluss`)**: `O(l)` prefix-difference Corrected Arc Crossings (`CAC`) with exact combinatorial parabolic baseline (plus optional `custom_iac` for direct `STUMPY` baseline plug-in).

## Installation

```bash
moon add ShiChengxu/moonstump@0.2.0
```

Import `ShiChengxu/moonstump` in `moon.pkg`:

```text
import {
  "ShiChengxu/moonstump" @stump,
}
```

## Usage Examples

### Batch Self-Join, Motifs, Discords, and FLUSS Segmentation

```moonbit
test "batch matrix profile mining and regime segmentation" {
  let series = [
    0.0, 1.0, 2.0, 0.0, 0.0, 1.0, 2.0, 0.0,
    0.0, 3.0, -3.0, 4.0,
    0.0, 1.0, 2.0, 0.0, 0.0, 1.0, 2.0, 0.0,
  ]
  let mp = @stump.stump(series, 4)
  let motifs = @stump.top_motifs(mp, series, 1)
  assert_eq(motifs.motifs()[0].primary_pair(), (0, 4))

  let discords = @stump.top_discords(mp, 1)
  assert_true(discords.discords()[0].distance() > 1.5)

  let seg = mp.fluss(2, excl_factor=1)
  assert_eq(seg.regime_locations().length(), 1)
}
```

### Online Streaming with Fixed-Length Sliding Window (`egress = true`)

```moonbit
test "streaming Stumpi with bounded sliding window" {
  let warmup = [9.0, 8.0, 7.0, 1.0, 3.0, 2.0, 5.0, 0.0, -1.0, 2.0, 4.0, 1.0]
  let stream = @stump.Stumpi::new(warmup, 4, egress=true)
  let step1 = stream.update(3.0)
  let step2 = stream.update(2.0)
  let step3 = stream.update(5.0)
  assert_eq(step1.profile_length(), 9)
  assert_eq(step2.profile_length(), 9)
  assert_eq(step3.latest_left_index(), 0)
  assert_true(step3.latest_left_distance() <= 1.0e-7)
}
```

## Real-World Examples & CLI

Run the portable real-data examples (NOAA Mauna Loa CO2 5-year slice & full 43-year 2,284-week monitoring pipeline, NOAA El Niño SST, SIDC Sunspots, and the large-scale pure-compute benchmark):

```bash
moon run examples/co2_seasonality --target js --deny-warn
moon run examples/co2_monitoring --target js --deny-warn
moon run examples/elnino_stream --target js --deny-warn
moon run examples/sunspots_regime --target js --deny-warn
moon run examples/scale_bench --target native --release -- 4096 32
```

Execute bounded JSON jobs through the thin Node.js file adapter (`16 MiB` input cap, strict UTF-8, `wx` non-overwriting output), including the three committed real-dataset jobs under `examples/data/`:

```bash
moon build --target js --deny-warn
node tools/moonstump.mjs examples/data/sample_job.json --out artifacts/sample_out.json
node tools/moonstump.mjs examples/data/co2_job.json --out artifacts/co2_out.json
node tools/moonstump.mjs examples/data/elnino_stream_job.json --out artifacts/elnino_out.json
node tools/moonstump.mjs examples/data/sunspots_fluss_job.json --out artifacts/sunspots_out.json
```

## Verification & Reproduction

Toolchain: `moonc >= 1.0.0-rc3` (verified on `moonc v1.0.0-rc3+59b6157b9`, `moon 0.1.20261218`), Node.js `22+`, Python `3.12+` (native Windows builds require MSVC x64). Run the full verification pipeline (requiring a clean Git working tree, `>= 10` commits, `--deny-warn` checks/builds/debug+release tests, 4 real-data examples, independent NumPy differential oracle + 3 deliberate output-corruption self-checks, `git archive` + `moon package` ZIP external consumers, CLI host & 21-case release boundary audit, and README code-block compilation):

```bash
python tools/verify.py --target wasm-gc
python tools/verify.py --target js
python tools/verify.py --target native
python tools/parity_bench.py --scale-sizes 4096,8192,16384 --repeats 3
```

Further details are documented in [docs/GUIDE.md](./docs/GUIDE.md) (integration & parameter selection), [docs/FINAL_REVIEW.md](./docs/FINAL_REVIEW.md), [docs/REGISTRY_RELEASE.md](./docs/REGISTRY_RELEASE.md), [docs/NUMERICS.md](./docs/NUMERICS.md), [docs/REAL_DATASETS.md](./docs/REAL_DATASETS.md), [docs/SCALE.md](./docs/SCALE.md), [docs/RELATED_WORK.md](./docs/RELATED_WORK.md), [THIRD_PARTY.md](./THIRD_PARTY.md), and [AI_USAGE.md](./AI_USAGE.md).

## License

Apache-2.0. See [LICENSE](./LICENSE) and [THIRD_PARTY.md](./THIRD_PARTY.md).
