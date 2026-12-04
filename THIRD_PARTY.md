# Third-Party Materials and Attribution

`MoonStump` is an original, clean-room MoonBit implementation of Time-Series Matrix Profile algorithms licensed under **Apache-2.0**. No source code was copied or mechanically translated from third-party libraries.

## 1. Runtime Dependencies

- **MoonBit Standard Library (`moonbitlang/core`)**: Apache-2.0. Zero external C/JS runtime dependencies are required by the core package `ShiChengxu/moonstump` or `ShiChengxu/moonstump/exchange`.

## 2. Algorithmic and Semantic References

- **Matrix Profile / STAMP / STOMP**: Chin-Chia Michael Yeh et al., *"Matrix Profile I: All Pairs Similarity Joins for Time Series"*, IEEE ICDM 2016; Yan Zhu et al., *"Matrix Profile II: Exploiting a Novel Algorithm and GPUs to Break the One Hundred Million Barrier for Time Series Motifs and Joins"*, IEEE ICDM 2016.
- **MPX (FFT-free Exact Diagonal Cross-Covariance Recurrence)**: Kaveh Kamgar, Yan Zhu, and Eamonn Keogh, *"Matrix Profile XVII: Indexing the Matrix Profile to Allow Arbitrary Range Queries"* / MPX recurrence formulation, 2018–2019.
- **FLUSS / FLOSS (Corrected Arc Crossings Semantic Segmentation)**: Shaghayegh Gharghabi et al., *"Matrix Profile VIII: Domain Agnostic Online Semantic Segmentation at Superhuman Performance Levels"*, IEEE ICDM 2017.
- **STUMPY (`TDAmeritrade/stumpy`)**: Sean M. Law, *"STUMPY: A Powerful and Scalable Python Library for Time Series Data Mining"*, JOSS 4(39), 1504 (2019), Repository: <https://github.com/TDAmeritrade/stumpy>, License: **BSD-3-Clause**. Used solely as a behavioral specification reference for edge cases (constant-subsequence distance convention, `NaN` isolation, exclusion zone defaults) and as an optional external differential test oracle in development/CI (`tools/stumpy_verify.py`). Not bundled or distributed in the MoonBit package.

## 3. Real-World Public-Domain Benchmark Datasets (`fixtures/real/`)

All committed real-world benchmark fixtures are extracted deterministically via `tools/prepare_datasets.py` from `statsmodels.datasets` (`0.14.4`) public-domain observational datasets:

1. **Mauna Loa Weekly Atmospheric CO2 (`co2.csv`)**: NOAA Global Monitoring Laboratory (1958–2001, 2,284 weekly observations including 59 missing sensor weeks). Status: **Public Domain** (`statsmodels.datasets.co2.COPYRIGHT`: *"This is public domain."*).
2. **Tropical Pacific Sea Surface Temperatures (`elnino.csv`)**: NOAA TAO Project / Niño region monthly sea surface temperatures (1950–2010, 61 years × 12 months = 732 observations). Status: **Public Domain** (`statsmodels.datasets.elnino.COPYRIGHT`: *"This data is in the public domain."*).
3. **Nile River Annual Flow at Aswan (`nile.csv`) & Yearly Sunspot Activity (`sunspots.csv`)**: Cobb (1978) / Durbin & Koopman (2001) hydrological series (1871–1970, 100 observations) and SIDC/NOAA yearly sunspot numbers (1700–2008, 309 observations). Status: **Public Domain** (`statsmodels.datasets.nile.COPYRIGHT` & `sunspots.COPYRIGHT`: *"This is public domain."*).
