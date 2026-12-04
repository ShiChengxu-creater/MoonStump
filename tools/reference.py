"""Independent NumPy brute-force oracle + deliberate corruption self-checks for C1-C5."""
import argparse
from datetime import datetime, timezone
import json
import math
import numpy as np

from common import ROOT, evidence_base, run


def _to_np(values):
    return np.array([np.nan if v is None else float(v) for v in values], dtype=np.float64)


def np_window_norms(ts: np.ndarray, m: int, sigma_tol: float = 1.0e-7):
    l = len(ts) - m + 1
    valid = np.zeros(l, dtype=bool)
    flat = np.zeros(l, dtype=bool)
    z = np.zeros((l, m), dtype=np.float64)
    for i in range(l):
        w = ts[i : i + m]
        if not np.all(np.isfinite(w)):
            continue
        valid[i] = True
        anchor = w[0]
        centered = (w - anchor) - np.mean(w - anchor)
        std = float(np.sqrt(np.mean(centered * centered)))
        if std <= sigma_tol:
            flat[i] = True
        else:
            z[i] = centered / std
    return valid, flat, z


def np_pair_dist(m: int, flat_a: bool, za: np.ndarray, flat_b: bool, zb: np.ndarray) -> float:
    if flat_a and flat_b:
        return 0.0
    if flat_a or flat_b:
        return math.sqrt(m)
    diff = za - zb
    return float(np.sqrt(np.dot(diff, diff)))


def np_stump(ts: np.ndarray, m: int, ez: int | None = None):
    if ez is None:
        ez = (m + 3) // 4
    l = len(ts) - m + 1
    valid, flat, z = np_window_norms(ts, m)
    p = np.full(l, np.inf)
    idx = np.full(l, -1, dtype=int)
    lp = np.full(l, np.inf)
    li = np.full(l, -1, dtype=int)
    rp = np.full(l, np.inf)
    ri = np.full(l, -1, dtype=int)
    for i in range(l):
        if not valid[i]:
            continue
        for j in range(l):
            if abs(i - j) <= ez or not valid[j]:
                continue
            d = np_pair_dist(m, bool(flat[i]), z[i], bool(flat[j]), z[j])
            if d < p[i] or (d == p[i] and (idx[i] < 0 or j < idx[i])):
                p[i] = d
                idx[i] = j
            if j < i and (d < lp[i] or (d == lp[i] and (li[i] < 0 or j < li[i]))):
                lp[i] = d
                li[i] = j
            if j > i and (d < rp[i] or (d == rp[i] and (ri[i] < 0 or j < ri[i]))):
                rp[i] = d
                ri[i] = j
    return p, idx, lp, li, rp, ri


def np_stump_ab(ta: np.ndarray, tb: np.ndarray, m: int):
    la, lb = len(ta) - m + 1, len(tb) - m + 1
    va, fa, za = np_window_norms(ta, m)
    vb, fb, zb = np_window_norms(tb, m)
    pab = np.full(la, np.inf)
    iab = np.full(la, -1, dtype=int)
    pba = np.full(lb, np.inf)
    iba = np.full(lb, -1, dtype=int)
    for i in range(la):
        if not va[i]:
            continue
        for j in range(lb):
            if not vb[j]:
                continue
            d = np_pair_dist(m, bool(fa[i]), za[i], bool(fb[j]), zb[j])
            if d < pab[i]:
                pab[i] = d
                iab[i] = j
            if d < pba[j]:
                pba[j] = d
                iba[j] = i
    return pab, iab, pba, iba


def np_fluss(mp_index: list[int], subseq_len: int, excl_factor: int = 5):
    n = len(mp_index)
    ac = np.zeros(n, dtype=int)
    valid_arcs = 0
    for i, j in enumerate(mp_index):
        if j >= 0 and i != j:
            lo, hi = (i, j) if i < j else (j, i)
            ac[lo:hi] += 1
            valid_arcs += 1
    scale = valid_arcs / n
    iac = np.array(
        [scale * (2.0 * (k + 1) * (n - 1 - k) / (n - 1)) if k < n - 1 else 0.0 for k in range(n)],
        dtype=np.float64,
    )
    ez = subseq_len * excl_factor
    cac = np.ones(n, dtype=np.float64)
    for k in range(ez, n - ez):
        if iac[k] > 0.0:
            cac[k] = min(1.0, max(0.0, ac[k] / iac[k]))
    return ac, iac, cac


def compare_profile_arrays(got_json: list, want_np: np.ndarray, got_idx: list[int], want_idx: np.ndarray, tol: float = 1.0e-7) -> float:
    assert len(got_json) == len(want_np) == len(got_idx) == len(want_idx)
    max_err = 0.0
    for k in range(len(want_np)):
        if np.isinf(want_np[k]):
            assert got_json[k] is None, f"expected null/inf at {k}, got {got_json[k]}"
            assert got_idx[k] == -1, f"expected index -1 at {k}, got {got_idx[k]}"
        else:
            assert got_json[k] is not None, f"unexpected null at {k}"
            err = abs(float(got_json[k]) - float(want_np[k]))
            if err > max_err:
                max_err = err
            assert err <= tol, f"profile mismatch at {k}: got={got_json[k]} want={want_np[k]} err={err}"
            if err <= 1.0e-11 and got_idx[k] != int(want_idx[k]):
                raise AssertionError(f"index mismatch at {k}: got={got_idx[k]} want={int(want_idx[k])}")
    return max_err


def invoke_job(payload: dict, target: str) -> dict:
    raw = json.dumps(payload, separators=(",", ":"))
    res = run(["moon", "run", "cmd/moonstump", "--target", target, "--deny-warn", "--", raw], target=target, capture=True)
    lines = [ln for ln in res.stdout.strip().splitlines() if ln.strip()]
    parsed = json.loads(lines[-1])
    assert parsed["ok"] is True, parsed
    return parsed


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("--target", choices=["native", "js", "wasm-gc"], required=True)
    args = parser.parse_args()

    fix = ROOT / "fixtures" / "real"
    co2_data = json.loads((fix / "co2_weekly.json").read_text("utf-8"))
    eln_data = json.loads((fix / "elnino_sst.json").read_text("utf-8"))
    reg_data = json.loads((fix / "regime_benchmarks.json").read_text("utf-8"))

    metrics = {}

    # C1: Cancellation-safe MASS with 1e8 DC offset + NaN + flat segment
    c1_series = [1.0e8 + math.sin(0.3 * i) for i in range(40)] + [None, 1.0e8 + 5.0, 1.0e8 + 5.0, 1.0e8 + 5.0, 1.0e8 + 5.0, 1.0e8 + 5.0]
    c1_query = [math.sin(0.3 * i) for i in range(5)]
    c1_res = invoke_job({"format": "moonstump/1", "mode": "mass", "query": c1_query, "series": c1_series}, args.target)
    v_s, f_s, z_s = np_window_norms(_to_np(c1_series), 5)
    _, f_q, z_q = np_window_norms(_to_np(c1_query), 5)
    want_mass = np.array([np_pair_dist(5, bool(f_q[0]), z_q[0], bool(f_s[i]), z_s[i]) if v_s[i] else np.inf for i in range(len(v_s))])
    c1_max_err = 0.0
    for i, w in enumerate(want_mass):
        g = c1_res["distances"][i]
        if np.isinf(w):
            assert g is None
        else:
            err = abs(float(g) - float(w))
            c1_max_err = max(c1_max_err, err)
            assert err <= 1.0e-7
    metrics["c1_mass_max_error"] = c1_max_err

    # C2 & C3: Real Mauna Loa CO2 (520 weeks, m=52, 59 real NaNs) Self-Join + Motifs + Discords
    co2_vals = co2_data["values"]
    c2_co2 = invoke_job(
        {"format": "moonstump/1", "mode": "stump", "window_size": 52, "top_k_motifs": 2, "top_k_discords": 3, "series": co2_vals},
        args.target,
    )
    wp, wi, wlp, wli, wrp, wri = np_stump(_to_np(co2_vals), 52)
    err_p = compare_profile_arrays(c2_co2["profile"], wp, c2_co2["index"], wi)
    err_l = compare_profile_arrays(c2_co2["left_profile"], wlp, c2_co2["left_index"], wli)
    err_r = compare_profile_arrays(c2_co2["right_profile"], wrp, c2_co2["right_index"], wri)
    assert c2_co2["discords"]["skipped_invalid"] == int(np.sum(np.isinf(wp)))
    assert len(c2_co2["motifs"]["items"]) == 2
    assert len(c2_co2["discords"]["items"]) == 3
    metrics["c2_co2_self_join_max_error"] = max(err_p, err_l, err_r)

    # C2 AB-Join: Real NOAA El Nino 1950-1979 vs 1980-2010 (360 vs 372 months, m=12)
    base_30 = eln_data["baseline_1950_1979"]
    mod_31 = eln_data["modern_1980_2010"]
    c2_ab = invoke_job(
        {"format": "moonstump/1", "mode": "stump_ab", "window_size": 12, "series": base_30, "series_b": mod_31},
        args.target,
    )
    wpab, wiab, wpba, wiba = np_stump_ab(_to_np(base_30), _to_np(mod_31), 12)
    err_ab = max(
        compare_profile_arrays(c2_ab["profile_ab"], wpab, c2_ab["index_ab"], wiab),
        compare_profile_arrays(c2_ab["profile_ba"], wpba, c2_ab["index_ba"], wiba),
    )
    metrics["c2_elnino_ab_join_max_error"] = err_ab

    # C4: Real El Nino streaming Stumpi (both egress=False and egress=True)
    eln_slice = eln_data["values"][300:480]  # 1975-1989 (180 months)
    warmup, stream = eln_slice[:72], eln_slice[72:]
    c4_grow = invoke_job(
        {"format": "moonstump/1", "mode": "stumpi", "window_size": 12, "egress": False, "series": warmup, "stream": stream},
        args.target,
    )
    gp, gi, glp, gli, grp, gri = np_stump(_to_np(eln_slice), 12)
    snap_g = c4_grow["snapshot"]
    err_grow = max(
        compare_profile_arrays(snap_g["profile"], gp, snap_g["index"], gi),
        compare_profile_arrays(snap_g["left_profile"], glp, snap_g["left_index"], gli),
        compare_profile_arrays(snap_g["right_profile"], grp, snap_g["right_index"], gri),
    )

    c4_slide = invoke_job(
        {"format": "moonstump/1", "mode": "stumpi", "window_size": 12, "egress": True, "series": warmup, "stream": stream},
        args.target,
    )
    sp, si, slp, sli, srp, sri = np_stump(_to_np(eln_slice[-72:]), 12)
    snap_s = c4_slide["snapshot"]
    err_slide = max(
        compare_profile_arrays(snap_s["profile"], sp, snap_s["index"], si),
        compare_profile_arrays(snap_s["left_profile"], slp, snap_s["left_index"], sli),
        compare_profile_arrays(snap_s["right_profile"], srp, snap_s["right_index"], sri),
    )
    metrics["c4_stumpi_max_error"] = max(err_grow, err_slide)

    # C5: Real SIDC Sunspots (309 years, m=11, excl_factor=3) FLUSS semantic segmentation
    sun_vals = reg_data["sunspots"]["values"]
    c5_fluss = invoke_job(
        {"format": "moonstump/1", "mode": "fluss", "window_size": 11, "num_regimes": 2, "excl_factor": 3, "series": sun_vals},
        args.target,
    )
    _, sun_idx, _, _, _, _ = np_stump(_to_np(sun_vals), 11)
    w_ac, w_iac, w_cac = np_fluss(sun_idx.tolist(), 11, excl_factor=3)
    assert c5_fluss["arc_counts"] == w_ac.tolist()
    err_cac = float(np.max(np.abs(np.array(c5_fluss["cac"], dtype=float) - w_cac)))
    assert err_cac <= 1.0e-12
    assert c5_fluss["regime_locations"] == [int(np.argmin(w_cac))]
    metrics["c5_fluss_cac_max_error"] = err_cac
    metrics["c5_sunspots_regime_year"] = 1700 + c5_fluss["regime_locations"][0]

    # Deliberate corruption self-checks: ensure the oracle rejects bad distances, indices, and CAC!
    corrupt_checks = 0
    bad_prof = list(c2_co2["profile"])
    first_valid = next(i for i, x in enumerate(bad_prof) if x is not None)
    bad_prof[first_valid] = float(bad_prof[first_valid]) + 1.0e-3
    try:
        compare_profile_arrays(bad_prof, wp, c2_co2["index"], wi)
    except AssertionError:
        corrupt_checks += 1
    else:
        raise SystemExit("Corruption self-check failed to catch perturbed profile distance")

    bad_idx = list(c2_co2["index"])
    bad_idx[first_valid] += 1
    try:
        compare_profile_arrays(c2_co2["profile"], wp, bad_idx, wi)
    except AssertionError:
        corrupt_checks += 1
    else:
        raise SystemExit("Corruption self-check failed to catch perturbed profile index")

    bad_cac = np.array(c5_fluss["cac"], dtype=float)
    bad_cac[100] -= 0.05
    if not (float(np.max(np.abs(bad_cac - w_cac))) > 1.0e-9):
        raise SystemExit("Corruption self-check failed to catch perturbed CAC")
    corrupt_checks += 1
    metrics["corruption_self_checks_caught"] = corrupt_checks

    out_dir = ROOT / "artifacts"
    out_dir.mkdir(exist_ok=True)
    report = dict(
        evidence_base(args.target, [["python", "tools/reference.py", "--target", args.target]]),
        status="passed",
        timestamp_utc=datetime.now(timezone.utc).isoformat(),
        metrics=metrics,
    )
    (out_dir / f"reference-{args.target}.json").write_text(json.dumps(report, indent=2) + "\n", encoding="utf-8")
    print(f"Independent NumPy reference & {corrupt_checks} corruption self-checks passed ({args.target}): {metrics}")


if __name__ == "__main__":
    main()
