///|
/// Full self-join Matrix Profile containing global, left (causal), and right nearest neighbors.
pub struct MatrixProfile {
  priv window_size : Int
  priv exclusion_zone : Int
  priv profile : Array[Double]
  priv index : Array[Int]
  priv left_profile : Array[Double]
  priv left_index : Array[Int]
  priv right_profile : Array[Double]
  priv right_index : Array[Int]
  priv valid_windows : Int
  priv flat_windows : Int
  priv evaluated_pairs : Int64
} derive(Eq, Debug)

///|
pub extend MatrixProfile with Eq::{equal, not_equal}

///|
pub extend MatrixProfile with @debug.Debug::{to_repr}

///|
fn update_neighbor(
  best_dist : Array[Double],
  best_idx : Array[Int],
  slot : Int,
  cand_dist : Double,
  cand_idx : Int,
) -> Unit {
  let cur_d = best_dist[slot]
  let cur_i = best_idx[slot]
  if cand_dist < cur_d ||
    (cand_dist == cur_d && (cur_i < 0 || cand_idx < cur_i)) {
    best_dist[slot] = cand_dist
    best_idx[slot] = cand_idx
  }
}

///|
fn direct_centered_cov(
  a : Array[Double],
  i : Int,
  mean_a_hi : Double,
  mean_a_lo : Double,
  b : Array[Double],
  j : Int,
  mean_b_hi : Double,
  mean_b_lo : Double,
  m : Int,
) -> Double {
  let mut sum = 0.0
  let mut u = 0
  while u < m {
    sum += (a[i + u] - mean_a_hi - mean_a_lo) *
      (b[j + u] - mean_b_hi - mean_b_lo)
    u += 1
  }
  sum
}

///|
fn prepare_mpx_deltas(
  series : Array[Double],
  stats : SeriesStats,
) -> (Array[Double], Array[Double], Array[Bool]) {
  let l = stats.profile_length()
  let m = stats.window_size()
  if l <= 1 {
    return ([], [], [])
  }
  let step_len = l - 1
  let df = Array::make(step_len, 0.0)
  let dg = Array::make(step_len, 0.0)
  let step_ok = Array::make(step_len, false)
  let means_hi = stats.means
  let means_lo = stats.means_lo
  for i in 0..<step_len {
    if stats.valid[i] && stats.valid[i + 1] {
      let incoming = series[i + m]
      let outgoing = series[i]
      df[i] = 0.5 * (incoming - outgoing)
      dg[i] = incoming -
        means_hi[i + 1] -
        means_lo[i + 1] +
        (outgoing - means_hi[i] - means_lo[i])
      step_ok[i] = true
    }
  }
  (df, dg, step_ok)
}

///|
/// Compute the exact self-join Matrix Profile (global, left, and right) via MPX diagonal recurrence.
pub fn stump(
  series : Array[Double],
  window_size : Int,
  config? : StumpConfig = StumpConfig::default(),
) -> MatrixProfile raise StumpError {
  let l = config.check_series_budget(series.length(), window_size)
  let ez = config.resolve_exclusion_zone(window_size)
  let planned_pairs = if l <= ez + 1 {
    0L
  } else {
    let rem = Int64::from_int(l - ez - 1)
    rem * (rem + 1L) / 2L
  }
  if planned_pairs > config.pair_evaluation_limit() {
    raise BudgetExceeded(
      "planned self-join pairs \{planned_pairs} exceed max_pair_evaluations \{config.pair_evaluation_limit()}",
    )
  }

  let stats = SeriesStats::prepare(series, window_size, config~)
  let (df, dg, step_ok) = prepare_mpx_deltas(series, stats)
  let inf = 1.0 / 0.0
  let profile = Array::make(l, inf)
  let index = Array::make(l, -1)
  let left_profile = Array::make(l, inf)
  let left_index = Array::make(l, -1)
  let right_profile = Array::make(l, inf)
  let right_index = Array::make(l, -1)

  let m_f = window_size.to_double()
  let sqrt_m = m_f.sqrt()
  let mut evaluated = 0L
  let reanchor_period = 256

  let mut lag = ez + 1
  while lag < l {
    let max_i = l - lag
    let mut have_cov = false
    let mut cov = 0.0
    let mut steps_since_anchor = 0
    let mut i = 0
    while i < max_i {
      let j = i + lag
      if !stats.is_valid(i) || !stats.is_valid(j) {
        have_cov = false
        i += 1
        continue
      }
      evaluated += 1L
      let flat_i = stats.is_flat(i)
      let flat_j = stats.is_flat(j)
      let dist = if flat_i || flat_j {
        have_cov = false
        z_dist_from_cov(0.0, m_f, sqrt_m, flat_i, 0.0, flat_j, 0.0)
      } else {
        let sigma_i = stats.sigma_at(i)
        let sigma_j = stats.sigma_at(j)
        if !have_cov ||
          steps_since_anchor >= reanchor_period ||
          i == 0 ||
          !step_ok[i - 1] ||
          !step_ok[j - 1] {
          cov = direct_centered_cov(
            series,
            i,
            stats.means[i],
            stats.means_lo[i],
            series,
            j,
            stats.means[j],
            stats.means_lo[j],
            window_size,
          )
          have_cov = true
          steps_since_anchor = 0
        } else {
          let t1 = df[i - 1] * dg[j - 1]
          let t2 = df[j - 1] * dg[i - 1]
          let scale = m_f * sigma_i * sigma_j
          if cov.abs() + t1.abs() + t2.abs() > 64.0 * scale {
            cov = direct_centered_cov(
              series,
              i,
              stats.means[i],
              stats.means_lo[i],
              series,
              j,
              stats.means[j],
              stats.means_lo[j],
              window_size,
            )
            steps_since_anchor = 0
          } else {
            cov += t1 + t2
            steps_since_anchor += 1
          }
        }
        z_dist_from_cov(cov, m_f, sqrt_m, false, sigma_i, false, sigma_j)
      }
      // j > i: j is to the right of i, i is to the left of j
      update_neighbor(right_profile, right_index, i, dist, j)
      update_neighbor(left_profile, left_index, j, dist, i)
      update_neighbor(profile, index, i, dist, j)
      update_neighbor(profile, index, j, dist, i)
      i += 1
    }
    lag += 1
  }

  {
    window_size,
    exclusion_zone: ez,
    profile,
    index,
    left_profile,
    left_index,
    right_profile,
    right_index,
    valid_windows: stats.valid_window_count(),
    flat_windows: stats.flat_window_count(),
    evaluated_pairs: evaluated,
  }
}

///|
pub fn MatrixProfile::length(self : MatrixProfile) -> Int {
  self.profile.length()
}

///|
pub fn MatrixProfile::window_size(self : MatrixProfile) -> Int {
  self.window_size
}

///|
pub fn MatrixProfile::exclusion_zone(self : MatrixProfile) -> Int {
  self.exclusion_zone
}

///|
pub fn MatrixProfile::profile(self : MatrixProfile) -> Array[Double] {
  self.profile.copy()
}

///|
pub fn MatrixProfile::index(self : MatrixProfile) -> Array[Int] {
  self.index.copy()
}

///|
pub fn MatrixProfile::left_profile(self : MatrixProfile) -> Array[Double] {
  self.left_profile.copy()
}

///|
pub fn MatrixProfile::left_index(self : MatrixProfile) -> Array[Int] {
  self.left_index.copy()
}

///|
pub fn MatrixProfile::right_profile(self : MatrixProfile) -> Array[Double] {
  self.right_profile.copy()
}

///|
pub fn MatrixProfile::right_index(self : MatrixProfile) -> Array[Int] {
  self.right_index.copy()
}

///|
pub fn MatrixProfile::valid_windows(self : MatrixProfile) -> Int {
  self.valid_windows
}

///|
pub fn MatrixProfile::flat_windows(self : MatrixProfile) -> Int {
  self.flat_windows
}

///|
pub fn MatrixProfile::evaluated_pairs(self : MatrixProfile) -> Int64 {
  self.evaluated_pairs
}
