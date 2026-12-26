///|
/// Bidirectional cross-series Matrix Profile (`AB-Join`) matching `A -> B` and `B -> A`.
pub struct AbMatrixProfile {
  priv window_size : Int
  priv profile_ab : Array[Double]
  priv index_ab : Array[Int]
  priv profile_ba : Array[Double]
  priv index_ba : Array[Int]
  priv valid_windows_a : Int
  priv valid_windows_b : Int
  priv evaluated_pairs : Int64
} derive(Eq, Debug)

///|
pub extend AbMatrixProfile with Eq::{equal, not_equal}

///|
pub extend AbMatrixProfile with @debug.Debug::{to_repr}

///|
fn eval_ab_diagonal(
  series_a : Array[Double],
  valid_a : Array[Bool],
  flat_a : Array[Bool],
  means_a_hi : Array[Double],
  means_a_lo : Array[Double],
  sigmas_a : Array[Double],
  df_a : Array[Double],
  dg_a : Array[Double],
  ok_a : Array[Bool],
  series_b : Array[Double],
  valid_b : Array[Bool],
  flat_b : Array[Bool],
  means_b_hi : Array[Double],
  means_b_lo : Array[Double],
  sigmas_b : Array[Double],
  df_b : Array[Double],
  dg_b : Array[Double],
  ok_b : Array[Bool],
  start_i : Int,
  start_j : Int,
  diag_len : Int,
  window_size : Int,
  m_f : Double,
  corr_ab : Array[Double],
  index_ab : Array[Int],
  corr_ba : Array[Double],
  index_ba : Array[Int],
) -> Int64 {
  let reanchor_period = 256
  let mut have_cov = false
  let mut cov = 0.0
  let mut steps_since_anchor = 0
  let mut evaluated = 0L
  let mut step = 0
  while step < diag_len {
    let i = start_i + step
    let j = start_j + step
    if !valid_a[i] || !valid_b[j] {
      have_cov = false
      step += 1
      continue
    }
    evaluated += 1L
    let flat_i = flat_a[i]
    let flat_j = flat_b[j]
    let corr = if flat_i && flat_j {
      have_cov = false
      1.0
    } else if flat_i || flat_j {
      have_cov = false
      0.5
    } else {
      let sigma_i = sigmas_a[i]
      let sigma_j = sigmas_b[j]
      if sigma_i > 1.0e140 || sigma_j > 1.0e140 {
        have_cov = false
        direct_corr(
          series_a,
          i,
          means_a_hi[i],
          means_a_lo[i],
          sigma_i,
          series_b,
          j,
          means_b_hi[j],
          means_b_lo[j],
          sigma_j,
          window_size,
        )
      } else {
        if !have_cov ||
          steps_since_anchor >= reanchor_period ||
          step == 0 ||
          !ok_a[i - 1] ||
          !ok_b[j - 1] {
          cov = direct_centered_cov(
            series_a,
            i,
            means_a_hi[i],
            means_a_lo[i],
            series_b,
            j,
            means_b_hi[j],
            means_b_lo[j],
            window_size,
          )
          have_cov = true
          steps_since_anchor = 0
        } else {
          let t1 = df_a[i - 1] * dg_b[j - 1]
          let t2 = df_b[j - 1] * dg_a[i - 1]
          let scale = m_f * sigma_i * sigma_j
          let next_cov = cov + t1 + t2
          if !finite_val(next_cov) ||
            !finite_val(scale) ||
            !(cov.abs() + t1.abs() + t2.abs() <= 64.0 * scale) {
            cov = direct_centered_cov(
              series_a,
              i,
              means_a_hi[i],
              means_a_lo[i],
              series_b,
              j,
              means_b_hi[j],
              means_b_lo[j],
              window_size,
            )
            steps_since_anchor = 0
          } else {
            cov = next_cov
            steps_since_anchor += 1
          }
        }
        let denom = m_f * sigma_i * sigma_j
        if denom <= 0.0 || !finite_val(denom) {
          0.5
        } else {
          clamp_corr(cov / denom)
        }
      }
    }
    update_max_corr(corr_ab, index_ab, i, corr, j)
    update_max_corr(corr_ba, index_ba, j, corr, i)
    step += 1
  }
  evaluated
}

///|
/// Compute the bidirectional cross-series Matrix Profile (`AB-Join`) between `series_a` and `series_b`.
/// Unlike self-join, no trivial-match exclusion zone is applied across distinct series.
pub fn stump_ab(
  series_a : Array[Double],
  series_b : Array[Double],
  window_size : Int,
  config? : StumpConfig = StumpConfig::default(),
) -> AbMatrixProfile raise StumpError {
  let l_a = config.check_series_budget(series_a.length(), window_size)
  let l_b = config.check_series_budget(series_b.length(), window_size)
  let planned_pairs = Int64::from_int(l_a) * Int64::from_int(l_b)
  if planned_pairs > config.pair_evaluation_limit() {
    raise BudgetExceeded(
      "planned AB-join pairs \{planned_pairs} exceed max_pair_evaluations \{config.pair_evaluation_limit()}",
    )
  }

  let stats_a = SeriesStats::prepare(series_a, window_size, config~)
  let stats_b = SeriesStats::prepare(series_b, window_size, config~)
  let (df_a, dg_a, ok_a) = prepare_mpx_deltas(series_a, stats_a)
  let (df_b, dg_b, ok_b) = prepare_mpx_deltas(series_b, stats_b)

  let corr_ab = Array::make(l_a, -2.0)
  let index_ab = Array::make(l_a, -1)
  let corr_ba = Array::make(l_b, -2.0)
  let index_ba = Array::make(l_b, -1)

  let m_f = window_size.to_double()
  let mut total_eval = 0L

  for j0 in 0..<l_b {
    let rem_b = l_b - j0
    let diag_len = if l_a < rem_b { l_a } else { rem_b }
    total_eval += eval_ab_diagonal(
      series_a,
      stats_a.valid,
      stats_a.flat,
      stats_a.means,
      stats_a.means_lo,
      stats_a.sigmas,
      df_a,
      dg_a,
      ok_a,
      series_b,
      stats_b.valid,
      stats_b.flat,
      stats_b.means,
      stats_b.means_lo,
      stats_b.sigmas,
      df_b,
      dg_b,
      ok_b,
      0,
      j0,
      diag_len,
      window_size,
      m_f,
      corr_ab,
      index_ab,
      corr_ba,
      index_ba,
    )
  }

  for i0 in 1..<l_a {
    let rem_a = l_a - i0
    let diag_len = if rem_a < l_b { rem_a } else { l_b }
    total_eval += eval_ab_diagonal(
      series_a,
      stats_a.valid,
      stats_a.flat,
      stats_a.means,
      stats_a.means_lo,
      stats_a.sigmas,
      df_a,
      dg_a,
      ok_a,
      series_b,
      stats_b.valid,
      stats_b.flat,
      stats_b.means,
      stats_b.means_lo,
      stats_b.sigmas,
      df_b,
      dg_b,
      ok_b,
      i0,
      0,
      diag_len,
      window_size,
      m_f,
      corr_ab,
      index_ab,
      corr_ba,
      index_ba,
    )
  }

  let inf = 1.0 / 0.0
  let profile_ab = Array::make(l_a, inf)
  for i in 0..<l_a {
    if index_ab[i] >= 0 {
      profile_ab[i] = corr_to_z_dist(corr_ab[i], m_f)
    }
  }
  let profile_ba = Array::make(l_b, inf)
  for j in 0..<l_b {
    if index_ba[j] >= 0 {
      profile_ba[j] = corr_to_z_dist(corr_ba[j], m_f)
    }
  }

  {
    window_size,
    profile_ab,
    index_ab,
    profile_ba,
    index_ba,
    valid_windows_a: stats_a.valid_window_count(),
    valid_windows_b: stats_b.valid_window_count(),
    evaluated_pairs: total_eval,
  }
}

///|
pub fn AbMatrixProfile::window_size(self : AbMatrixProfile) -> Int {
  self.window_size
}

///|
pub fn AbMatrixProfile::length_a(self : AbMatrixProfile) -> Int {
  self.profile_ab.length()
}

///|
pub fn AbMatrixProfile::length_b(self : AbMatrixProfile) -> Int {
  self.profile_ba.length()
}

///|
pub fn AbMatrixProfile::profile_ab(self : AbMatrixProfile) -> Array[Double] {
  self.profile_ab.copy()
}

///|
pub fn AbMatrixProfile::index_ab(self : AbMatrixProfile) -> Array[Int] {
  self.index_ab.copy()
}

///|
pub fn AbMatrixProfile::profile_ba(self : AbMatrixProfile) -> Array[Double] {
  self.profile_ba.copy()
}

///|
pub fn AbMatrixProfile::index_ba(self : AbMatrixProfile) -> Array[Int] {
  self.index_ba.copy()
}

///|
pub fn AbMatrixProfile::valid_windows_a(self : AbMatrixProfile) -> Int {
  self.valid_windows_a
}

///|
pub fn AbMatrixProfile::valid_windows_b(self : AbMatrixProfile) -> Int {
  self.valid_windows_b
}

///|
pub fn AbMatrixProfile::evaluated_pairs(self : AbMatrixProfile) -> Int64 {
  self.evaluated_pairs
}
