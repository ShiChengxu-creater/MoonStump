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
    if denom <= 0.0 {
      sqrt_m
    } else {
      let raw_corr = cov / denom
      let corr = if raw_corr > 1.0 {
        1.0
      } else if raw_corr < -1.0 {
        -1.0
      } else {
        raw_corr
      }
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
  if !q_flat {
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
      let t_mean_hi = t_stats.means[i]
      let t_mean_lo = t_stats.means_lo[i]
      let mut cov = 0.0
      for k in 0..<m {
        cov += centered_q[k] * (series[i + k] - t_mean_hi - t_mean_lo)
      }
      z_dist_from_cov(
        cov,
        m_f,
        sqrt_m,
        false,
        q_sigma,
        false,
        t_stats.sigma_at(i),
      )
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
