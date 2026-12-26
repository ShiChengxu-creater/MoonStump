///|
/// Output of a single-query Z-normalized Euclidean distance profile (`MASS`).
pub struct DistanceProfile {
  priv distances : Array[Double]
  priv nearest_index : Int
  priv nearest_distance : Double
  priv valid_candidates : Int
} derive(Eq, Debug)

///|
pub extend DistanceProfile with Eq::{equal, not_equal}

///|
pub extend DistanceProfile with @debug.Debug::{to_repr}

///|
fn clamp_corr(raw : Double) -> Double {
  if !finite_val(raw) {
    0.0
  } else if raw > 1.0 {
    1.0
  } else if raw < -1.0 {
    -1.0
  } else {
    raw
  }
}

///|
/// Overflow-safe direct Z-normalized Pearson correlation between windows `a[i..i+m)` and `b[j..j+m)`.
fn direct_corr(
  a : Array[Double],
  i : Int,
  mean_a_hi : Double,
  mean_a_lo : Double,
  sigma_a : Double,
  b : Array[Double],
  j : Int,
  mean_b_hi : Double,
  mean_b_lo : Double,
  sigma_b : Double,
  m : Int,
) -> Double {
  if sigma_a <= 0.0 || sigma_b <= 0.0 {
    return 0.5
  }
  let m_f = m.to_double()
  let denom = m_f * sigma_a * sigma_b
  if sigma_a > 1.0e140 ||
    sigma_b > 1.0e140 ||
    !finite_val(denom) ||
    denom <= 0.0 {
    let scale_a = sigma_a > 1.0e140
    let scale_b = sigma_b > 1.0e140
    let ma_s = if scale_a {
      mean_a_hi / sigma_a + mean_a_lo / sigma_a
    } else {
      0.0
    }
    let mb_s = if scale_b {
      mean_b_hi / sigma_b + mean_b_lo / sigma_b
    } else {
      0.0
    }
    let mut sum = 0.0
    let mut u = 0
    while u < m {
      let za = if scale_a {
        a[i + u] / sigma_a - ma_s
      } else {
        (a[i + u] - mean_a_hi - mean_a_lo) / sigma_a
      }
      let zb = if scale_b {
        b[j + u] / sigma_b - mb_s
      } else {
        (b[j + u] - mean_b_hi - mean_b_lo) / sigma_b
      }
      sum += za * zb
      u += 1
    }
    clamp_corr(sum / m_f)
  } else {
    let mut cov = 0.0
    let mut u = 0
    while u < m {
      cov += (a[i + u] - mean_a_hi - mean_a_lo) *
        (b[j + u] - mean_b_hi - mean_b_lo)
      u += 1
    }
    clamp_corr(cov / denom)
  }
}

///|
fn z_dist_from_cov(
  cov : Double,
  m_f : Double,
  sqrt_m : Double,
  flat_a : Bool,
  sigma_a : Double,
  flat_b : Bool,
  sigma_b : Double,
) -> Double {
  if flat_a && flat_b {
    0.0
  } else if flat_a || flat_b {
    sqrt_m
  } else {
    let denom = m_f * sigma_a * sigma_b
    if denom <= 0.0 || !finite_val(denom) {
      sqrt_m
    } else {
      let corr = clamp_corr(cov / denom)
      let sq = 2.0 * m_f * (1.0 - corr)
      if sq <= 0.0 {
        0.0
      } else {
        sq.sqrt()
      }
    }
  }
}

///|
/// Compute the exact Z-normalized Euclidean distance profile of `query` across `series`.
/// Windows in `series` containing non-finite values receive `+Infinity`.
pub fn distance_profile(
  query : Array[Double],
  series : Array[Double],
  config? : StumpConfig = StumpConfig::default(),
) -> DistanceProfile raise StumpError {
  let m = query.length()
  let l = config.check_series_budget(series.length(), m)
  if Int64::from_int(l) > config.pair_evaluation_limit() {
    raise BudgetExceeded(
      "query evaluations \{l} exceed max_pair_evaluations \{config.pair_evaluation_limit()}",
    )
  }
  for k, v in query {
    if !finite_val(v) {
      raise InvalidArgument("query contains non-finite value at index \{k}")
    }
  }

  let q_stats = SeriesStats::prepare(query, m, config~)
  let q_flat = q_stats.is_flat(0)
  let q_mean_hi = q_stats.means[0]
  let q_mean_lo = q_stats.means_lo[0]
  let q_sigma = q_stats.sigma_at(0)
  let centered_q = Array::make(m, 0.0)
  let q_huge = q_sigma > 1.0e140
  if !q_flat && !q_huge {
    for k in 0..<m {
      centered_q[k] = query[k] - q_mean_hi - q_mean_lo
    }
  }

  let t_stats = SeriesStats::prepare(series, m, config~)
  let m_f = m.to_double()
  let sqrt_m = m_f.sqrt()
  let inf = 1.0 / 0.0
  let out = Array::make(l, inf)
  let mut best_dist = inf
  let mut best_idx = -1
  let mut valid_cnt = 0

  for i in 0..<l {
    if !t_stats.is_valid(i) {
      continue
    }
    valid_cnt += 1
    let t_flat = t_stats.is_flat(i)
    let dist = if q_flat || t_flat {
      z_dist_from_cov(0.0, m_f, sqrt_m, q_flat, q_sigma, t_flat, 0.0)
    } else {
      let t_sigma = t_stats.sigma_at(i)
      let t_mean_hi = t_stats.means[i]
      let t_mean_lo = t_stats.means_lo[i]
      if q_huge || t_sigma > 1.0e140 {
        let corr = direct_corr(
          query, 0, q_mean_hi, q_mean_lo, q_sigma, series, i, t_mean_hi, t_mean_lo,
          t_sigma, m,
        )
        corr_to_z_dist(corr, m_f)
      } else {
        let mut cov = 0.0
        for k in 0..<m {
          cov += centered_q[k] * (series[i + k] - t_mean_hi - t_mean_lo)
        }
        z_dist_from_cov(cov, m_f, sqrt_m, false, q_sigma, false, t_sigma)
      }
    }
    out[i] = dist
    if dist < best_dist {
      best_dist = dist
      best_idx = i
    }
  }

  {
    distances: out,
    nearest_index: best_idx,
    nearest_distance: best_dist,
    valid_candidates: valid_cnt,
  }
}

///|
pub fn DistanceProfile::distances(self : DistanceProfile) -> Array[Double] {
  self.distances.copy()
}

///|
pub fn DistanceProfile::length(self : DistanceProfile) -> Int {
  self.distances.length()
}

///|
pub fn DistanceProfile::nearest_index(self : DistanceProfile) -> Int {
  self.nearest_index
}

///|
pub fn DistanceProfile::nearest_distance(self : DistanceProfile) -> Double {
  self.nearest_distance
}

///|
pub fn DistanceProfile::valid_candidates(self : DistanceProfile) -> Int {
  self.valid_candidates
}
