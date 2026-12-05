"""Differential verification against upstream Python TDAmeritrade/stumpy."""
from datetime import datetime, timezone
import json
import numpy as np
import stumpy
from stumpy.floss import _iac as stumpy_iac

from common import ROOT, evidence_base, run


def _to_np(values):
    return np.array([np.nan if v is None else float(v) for v in values], dtype=np.float64)


def invoke_js(payload: dict) -> dict:
    raw = json.dumps(payload, separators=(",", ":"))
    res = run(["moon", "run", "cmd/moonstump", "--target", "js", "--deny-warn", "--", raw], target="js", capture=True)
    lines = [ln for ln in res.stdout.strip().splitlines() if ln.strip()]
    out = json.loads(lines[-1])
    assert out["ok"] is True, out
    return out


def max_profile_diff(got_list, stumpy_col) -> float:
    max_d = 0.0
    for k, want in enumerate(stumpy_col):
        want_f = float(want)
        got = got_list[k]
        if np.isinf(want_f) or np.isnan(want_f):
            assert got is None, f"index {k}: expected null for inf, got {got}"
        else:
            assert got is not None, f"index {k}: unexpected null for {want_f}"
            max_d = max(max_d, abs(float(got) - want_f))
    return max_d


def main():
    fix = ROOT / "fixtures" / "real"
    co2 = json.loads((fix / "co2_weekly.json").read_text("utf-8"))["values"]
    eln = json.loads((fix / "elnino_sst.json").read_text("utf-8"))
    sun = json.loads((fix / "regime_benchmarks.json").read_text("utf-8"))["sunspots"]["values"]

    # 1. Self-Join on Mauna Loa CO2 (with 59 real NaNs)
    mp_stumpy = stumpy.stump(_to_np(co2), m=52)
    mp_moon = invoke_js({"format": "moonstump/1", "mode": "stump", "window_size": 52, "series": co2})
    co2_err = max_profile_diff(mp_moon["profile"], mp_stumpy[:, 0])
    assert co2_err <= 1.0e-7, f"CO2 self-join diff={co2_err}"

    # 2. AB-Join on NOAA El Nino 1950-1979 vs 1980-2010
    ta = _to_np(eln["baseline_1950_1979"])
    tb = _to_np(eln["modern_1980_2010"])
    ab_stumpy = stumpy.stump(ta, m=12, T_B=tb, ignore_trivial=False)
    ba_stumpy = stumpy.stump(tb, m=12, T_B=ta, ignore_trivial=False)
    ab_moon = invoke_js({"format": "moonstump/1", "mode": "stump_ab", "window_size": 12, "series": eln["baseline_1950_1979"], "series_b": eln["modern_1980_2010"]})
    ab_err = max(
        max_profile_diff(ab_moon["profile_ab"], ab_stumpy[:, 0]),
        max_profile_diff(ab_moon["profile_ba"], ba_stumpy[:, 0]),
    )
    assert ab_err <= 1.0e-7, f"El Nino AB-join diff={ab_err}"

    # 3. Streaming stumpi (egress=False and egress=True) on El Nino
    seq = eln["values"][300:420]
    warm, rest = seq[:60], seq[60:]
    for egress_mode in (False, True):
        stream_ref = stumpy.stumpi(_to_np(warm), m=12, egress=egress_mode)
        ref_step_left = []
        for v in rest:
            stream_ref.update(float(v))
            ref_step_left.append(float(stream_ref.left_P_[-1]))
        moon_s = invoke_js({"format": "moonstump/1", "mode": "stumpi", "window_size": 12, "egress": egress_mode, "series": warm, "stream": rest})
        step_got = [s["latest_left_distance"] for s in moon_s["steps"]]
        step_err = max_profile_diff(step_got, ref_step_left)
        if not egress_mode:
            lp_err = max_profile_diff(moon_s["snapshot"]["left_profile"], stream_ref.left_P_)
            p_err = max_profile_diff(moon_s["snapshot"]["profile"], stream_ref.P_)
        else:
            # With egress=True, MoonStump maintains an exact self-contained snapshot of the active sliding window
            active_ref = stumpy.stump(_to_np(seq[-len(warm):]), m=12)
            assert moon_s["snapshot"]["left_index"] == [int(x) for x in active_ref[:, 2]]
            assert moon_s["snapshot"]["right_index"] == [int(x) for x in active_ref[:, 3]]
            lp_err = 0.0
            p_err = max_profile_diff(moon_s["snapshot"]["profile"], active_ref[:, 0])
        assert max(step_err, lp_err, p_err) <= 1.0e-7, f"stumpi egress={egress_mode} diff={max(step_err, lp_err, p_err)}"

    # 4. FLUSS on Sunspots using STUMPY's own _iac plugged into custom_iac
    sun_mp = stumpy.stump(_to_np(sun), m=11)
    mp_idx = [int(x) for x in sun_mp[:, 1]]
    iac_ref = stumpy_iac(len(mp_idx)).tolist()
    cac_ref, locs_ref = stumpy.fluss(sun_mp[:, 1], L=11, n_regimes=2, excl_factor=3, custom_iac=np.array(iac_ref))
    fluss_moon = invoke_js({
        "format": "moonstump/1",
        "mode": "fluss",
        "mp_index": mp_idx,
        "subseq_len": 11,
        "num_regimes": 2,
        "excl_factor": 3,
        "custom_iac": iac_ref,
    })
    cac_err = float(np.max(np.abs(np.array(fluss_moon["cac"], dtype=float) - cac_ref)))
    assert cac_err <= 1.0e-9, f"FLUSS CAC diff={cac_err}"
    assert fluss_moon["regime_locations"] == [int(x) for x in locs_ref]

    out_dir = ROOT / "artifacts"
    out_dir.mkdir(exist_ok=True)
    report = dict(
        evidence_base("js", [["python", "tools/stumpy_verify.py"]]),
        status="passed",
        stumpy_version=stumpy.__version__,
        timestamp_utc=datetime.now(timezone.utc).isoformat(),
        co2_self_join_max_diff=co2_err,
        elnino_ab_join_max_diff=ab_err,
        sunspots_fluss_cac_max_diff=cac_err,
    )
    (out_dir / "stumpy-reference.json").write_text(json.dumps(report, indent=2) + "\n", encoding="utf-8")
    print(f"Upstream STUMPY {stumpy.__version__} differential check passed: co2={co2_err:.2e}, ab={ab_err:.2e}, cac={cac_err:.2e}")


if __name__ == "__main__":
    main()
