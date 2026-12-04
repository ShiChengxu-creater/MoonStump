"""Extract deterministic, SHA-256-verified public-domain fixtures from statsmodels.datasets."""
from hashlib import sha256
import json
import math
from pathlib import Path
import statsmodels.datasets as ds

ROOT = Path(__file__).resolve().parents[1]


def file_sha256(path: Path) -> str:
    return sha256(path.read_bytes()).hexdigest()


def clean_float_list(values):
    out = []
    for v in values:
        fv = float(v)
        if math.isnan(fv) or math.isinf(fv):
            out.append(None)
        else:
            out.append(round(fv, 8))
    return out


def prepare(dest_dir: Path) -> dict:
    dest_dir.mkdir(parents=True, exist_ok=True)
    ds_root = Path(ds.__file__).resolve().parent

    co2_csv = ds_root / "co2" / "co2.csv"
    co2_df = ds.co2.load_pandas().data
    co2_slice = co2_df.iloc[:520]
    co2_payload = {
        "dataset": "mauna_loa_co2_weekly",
        "license": "Public Domain (NOAA Global Monitoring Laboratory / statsmodels.datasets.co2)",
        "source_file": "statsmodels/datasets/co2/co2.csv",
        "source_sha256": file_sha256(co2_csv),
        "window_size": 52,
        "start_index": str(co2_slice.index[0]),
        "end_index": str(co2_slice.index[-1]),
        "length": int(len(co2_slice)),
        "missing_count": int(co2_slice["co2"].isna().sum()),
        "values": clean_float_list(co2_slice["co2"].tolist()),
    }
    (dest_dir / "co2_weekly.json").write_text(
        json.dumps(co2_payload, indent=2) + "\n", encoding="utf-8"
    )

    elnino_csv = ds_root / "elnino" / "elnino.csv"
    elnino_df = ds.elnino.load_pandas().data.sort_values("YEAR")
    months = ["JAN", "FEB", "MAR", "APR", "MAY", "JUN", "JUL", "AUG", "SEP", "OCT", "NOV", "DEC"]
    sst_values = []
    years = []
    for _, row in elnino_df.iterrows():
        yr = int(row["YEAR"])
        for m_idx, col in enumerate(months, start=1):
            sst_values.append(float(row[col]))
            years.append(f"{yr:04d}-{m_idx:02d}")
    elnino_payload = {
        "dataset": "noaa_elnino_monthly_sst",
        "license": "Public Domain (NOAA TAO Project / statsmodels.datasets.elnino)",
        "source_file": "statsmodels/datasets/elnino/elnino.csv",
        "source_sha256": file_sha256(elnino_csv),
        "window_size": 12,
        "start_month": years[0],
        "end_month": years[-1],
        "length": len(sst_values),
        "values": clean_float_list(sst_values),
        "baseline_1950_1979": clean_float_list(sst_values[:360]),
        "modern_1980_2010": clean_float_list(sst_values[360:]),
    }
    (dest_dir / "elnino_sst.json").write_text(
        json.dumps(elnino_payload, indent=2) + "\n", encoding="utf-8"
    )

    nile_csv = ds_root / "nile" / "nile.csv"
    nile_df = ds.nile.load_pandas().data.sort_values("year")
    sun_csv = ds_root / "sunspots" / "sunspots.csv"
    sun_df = ds.sunspots.load_pandas().data.sort_values("YEAR")
    regime_payload = {
        "dataset": "nile_and_sunspots_regimes",
        "license": "Public Domain (Cobb 1978 Aswan Nile Flow & SIDC/NOAA Sunspots / statsmodels.datasets)",
        "nile": {
            "source_file": "statsmodels/datasets/nile/nile.csv",
            "source_sha256": file_sha256(nile_csv),
            "window_size": 10,
            "start_year": int(nile_df["year"].iloc[0]),
            "end_year": int(nile_df["year"].iloc[-1]),
            "known_regime_shift_year": 1898,
            "known_regime_shift_index": 27,
            "length": int(len(nile_df)),
            "values": clean_float_list(nile_df["volume"].tolist()),
        },
        "sunspots": {
            "source_file": "statsmodels/datasets/sunspots/sunspots.csv",
            "source_sha256": file_sha256(sun_csv),
            "window_size": 11,
            "start_year": int(sun_df["YEAR"].iloc[0]),
            "end_year": int(sun_df["YEAR"].iloc[-1]),
            "length": int(len(sun_df)),
            "values": clean_float_list(sun_df["SUNACTIVITY"].tolist()),
        },
    }
    (dest_dir / "regime_benchmarks.json").write_text(
        json.dumps(regime_payload, indent=2) + "\n", encoding="utf-8"
    )

    manifest = {
        "generator": "tools/prepare_datasets.py",
        "statsmodels_version": "0.14.4",
        "files": {
            name: {
                "bytes": (dest_dir / name).stat().st_size,
                "sha256": file_sha256(dest_dir / name),
            }
            for name in ["co2_weekly.json", "elnino_sst.json", "regime_benchmarks.json"]
        },
    }
    (dest_dir / "manifest.json").write_text(
        json.dumps(manifest, indent=2) + "\n", encoding="utf-8"
    )
    return manifest


if __name__ == "__main__":
    print(json.dumps(prepare(ROOT / "fixtures" / "real"), indent=2))
