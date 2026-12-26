///|
/// Precomputed cancellation-safe sliding window statistics and validity masks.
pub struct SeriesStats {
  priv series : Array[Double]
  priv window_size : Int
  priv profile_len : Int
  priv valid : Array[Bool]
  priv flat : Array[Bool]
  priv means : Array[Double]
  priv means_lo : Array[Double]
  priv sigmas : Array[Double]
  priv valid_count : Int
  priv flat_count : Int
} derive(Eq, Debug)

///|
pub extend SeriesStats with Eq::{equal, not_equal}

///|
pub extend SeriesStats with @debug.Debug::{to_repr}

///|
fn finite_val(v : Double) -> Bool {
  !v.is_nan() && !v.is_inf()
}

///|
/// Exact error-free transformation (Knuth TwoSum): a + b = s + e with |e| <= 0.5 ulp(s).
fn two_sum(a : Double, b : Double) -> (Double, Double) {
  let s = a + b
  let v = s - a
  let e = a - (s - v) + (b - v)
  (s, e)
}

///|
/// Scale-normalized fallback statistics for extreme-magnitude finite windows (e.g. ±1e200)
/// where unscaled `delta * delta2` would overflow IEEE-754 Double.
fn safe_window_stats_scaled(
  series : Array[Double],
  start : Int,
  m : Int,
  sigma_threshold : Double,
) -> (Bool, Bool, Double, Double, Double) {
  let mut max_abs = 0.0
  for u in 0..<m {
    let v = series[start + u]
    if !finite_val(v) {
      return (false, false, 0.0, 0.0, 0.0)
    }
    let a = v.abs()
    if a > max_abs {
      max_abs = a
    }
  }
  if max_abs == 0.0 {
    return (true, true, 0.0, 0.0, 0.0)
  }
  let s_anc = series[start] / max_abs
  let mut count = 0
  let mut s_rel_mean = 0.0
  let mut s_m2 = 0.0
  for u in 0..<m {
    let x = series[start + u] / max_abs - s_anc
    count += 1
    let delta = x - s_rel_mean
    s_rel_mean += delta / count.to_double()
    let delta2 = x - s_rel_mean
    s_m2 += delta * delta2
  }
  let m_f = m.to_double()
  let scaled_var = if s_m2 > 0.0 { s_m2 / m_f } else { 0.0 }
  let sigma = scaled_var.sqrt() * max_abs
  let is_flat = sigma <= sigma_threshold
  let mean_hi = (s_anc + s_rel_mean) * max_abs
  (true, is_flat, mean_hi, 0.0, if is_flat { 0.0 } else { sigma })
}

///|
fn compute_segment_welford(
  series : Array[Double],
  seg_start : Int,
  seg_len : Int,
  m : Int,
  sigma_threshold : Double,
  valid : Array[Bool],
  flat : Array[Bool],
  means : Array[Double],
  means_lo : Array[Double],
  sigmas : Array[Double],
) -> (Int, Int) {
  // Local means stored relative to block start (for prefix) and block end-1 (for suffix)
  // so 53-bit mantissa precision is preserved even under 1e9+ DC offsets.
  let suf_rel_mean = Array::make(seg_len, 0.0)
  let suf_anchor = Array::make(seg_len, 0.0)
  let suf_m2 = Array::make(seg_len, 0.0)
  let pre_rel_mean = Array::make(seg_len, 0.0)
  let pre_anchor = Array::make(seg_len, 0.0)
  let pre_m2 = Array::make(seg_len, 0.0)

  let mut block_start = 0
  while block_start < seg_len {
    let block_end = if block_start + m < seg_len {
      block_start + m
    } else {
      seg_len
    }
    let f_anc = series[seg_start + block_start]
    let mut f_count = 0
    let mut f_mean = 0.0
    let mut f_m2 = 0.0
    let mut idx = block_start
    while idx < block_end {
      let x = series[seg_start + idx] - f_anc
      f_count += 1
      let delta = x - f_mean
      f_mean += delta / f_count.to_double()
      let delta2 = x - f_mean
      f_m2 += delta * delta2
      pre_anchor[idx] = f_anc
      pre_rel_mean[idx] = f_mean
      pre_m2[idx] = f_m2
      idx += 1
    }

    let b_anc = series[seg_start + block_end - 1]
    let mut b_count = 0
    let mut b_mean = 0.0
    let mut b_m2 = 0.0
    let mut b_idx = block_end - 1
    while b_idx >= block_start {
      let x = series[seg_start + b_idx] - b_anc
      b_count += 1
      let delta = x - b_mean
      b_mean += delta / b_count.to_double()
      let delta2 = x - b_mean
      b_m2 += delta * delta2
      suf_anchor[b_idx] = b_anc
      suf_rel_mean[b_idx] = b_mean
      suf_m2[b_idx] = b_m2
      b_idx -= 1
    }
    block_start += m
  }

  let m_f = m.to_double()
  let windows = seg_len - m + 1
  let mut v_cnt = 0
  let mut f_cnt = 0
  let mut u = 0
  while u < windows {
    let out_idx = seg_start + u
    let (mean_hi, mean_lo, m2_val) = if u % m == 0 {
      let (hi, lo) = two_sum(suf_anchor[u], suf_rel_mean[u])
      (hi, lo, suf_m2[u])
    } else {
      let split = (u / m + 1) * m
      let r = u + m - 1
      let n1 = (split - u).to_double()
      let n2 = (r - split + 1).to_double()
      let anc1 = suf_anchor[u]
      let anc2 = pre_anchor[r]
      let rel1 = suf_rel_mean[u]
      let rel2 = pre_rel_mean[r]
      let delta = anc2 - anc1 + (rel2 - rel1)
      let (hi, lo) = two_sum(anc1, rel1 + delta * (n2 / m_f))
      let combined_m2 = suf_m2[u] + pre_m2[r] + delta * delta * (n1 * n2 / m_f)
      (hi, lo, combined_m2)
    }
    let variance = if m2_val > 0.0 { m2_val / m_f } else { 0.0 }
    if !finite_val(mean_hi) ||
      !finite_val(mean_lo) ||
      !finite_val(m2_val) ||
      !finite_val(variance) {
      let (ok_s, flat_s, mh_s, ml_s, sig_s) = safe_window_stats_scaled(
        series, out_idx, m, sigma_threshold,
      )
      valid[out_idx] = ok_s
      flat[out_idx] = flat_s
      means[out_idx] = mh_s
      means_lo[out_idx] = ml_s
      sigmas[out_idx] = sig_s
      if ok_s {
        v_cnt += 1
        if flat_s {
          f_cnt += 1
        }
      }
      u += 1
      continue
    }
    let sigma_val = variance.sqrt()
    let is_flat = sigma_val <= sigma_threshold
    valid[out_idx] = true
    flat[out_idx] = is_flat
    means[out_idx] = mean_hi
    means_lo[out_idx] = mean_lo
    sigmas[out_idx] = if is_flat { 0.0 } else { sigma_val }
    v_cnt += 1
    if is_flat {
      f_cnt += 1
    }
    u += 1
  }
  (v_cnt, f_cnt)
}

///|
/// Compute sliding window statistics using anchored chunked Chan-Welford aggregation.
/// Non-finite values (`NaN`, `±Infinity`) are isolated to the windows overlapping them.
pub fn SeriesStats::prepare(
  series : Array[Double],
  window_size : Int,
  config? : StumpConfig = StumpConfig::default(),
) -> SeriesStats raise StumpError {
  let n = series.length()
  let profile_len = config.check_series_budget(n, window_size)
  let owned = series.copy()
  let valid = Array::make(profile_len, false)
  let flat = Array::make(profile_len, false)
  let means = Array::make(profile_len, 0.0)
  let means_lo = Array::make(profile_len, 0.0)
  let sigmas = Array::make(profile_len, 0.0)
  let mut total_valid = 0
  let mut total_flat = 0

  let mut i = 0
  while i < n {
    if !finite_val(owned[i]) {
      i += 1
      continue
    }
    let seg_start = i
    while i < n && finite_val(owned[i]) {
      i += 1
    }
    let seg_len = i - seg_start
    if seg_len >= window_size {
      let (vc, fc) = compute_segment_welford(
        owned,
        seg_start,
        seg_len,
        window_size,
        config.sigma_threshold_value(),
        valid,
        flat,
        means,
        means_lo,
        sigmas,
      )
      total_valid += vc
      total_flat += fc
    }
  }

  {
    series: owned,
    window_size,
    profile_len,
    valid,
    flat,
    means,
    means_lo,
    sigmas,
    valid_count: total_valid,
    flat_count: total_flat,
  }
}

///|
pub fn SeriesStats::series_length(self : SeriesStats) -> Int {
  self.series.length()
}

///|
pub fn SeriesStats::window_size(self : SeriesStats) -> Int {
  self.window_size
}

///|
pub fn SeriesStats::profile_length(self : SeriesStats) -> Int {
  self.profile_len
}

///|
pub fn SeriesStats::valid_window_count(self : SeriesStats) -> Int {
  self.valid_count
}

///|
pub fn SeriesStats::flat_window_count(self : SeriesStats) -> Int {
  self.flat_count
}

///|
pub fn SeriesStats::is_valid(self : SeriesStats, index : Int) -> Bool {
  self.valid[index]
}

///|
pub fn SeriesStats::is_flat(self : SeriesStats, index : Int) -> Bool {
  self.flat[index]
}

///|
pub fn SeriesStats::mean_at(self : SeriesStats, index : Int) -> Double {
  self.means[index]
}

///|
pub fn SeriesStats::sigma_at(self : SeriesStats, index : Int) -> Double {
  self.sigmas[index]
}

///|
pub fn SeriesStats::values(self : SeriesStats) -> Array[Double] {
  self.series.copy()
}
