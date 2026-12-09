///|
/// Per-step report returned after appending one streaming sample to `Stumpi`.
pub struct StepReport {
  priv step_count : Int
  priv profile_length : Int
  priv latest_distance : Double
  priv latest_index : Int
  priv latest_left_distance : Double
  priv latest_left_index : Int
  priv evicted_repairs : Int
} derive(Eq, Debug)

///|
pub extend StepReport with Eq::{equal, not_equal}

///|
pub extend StepReport with @debug.Debug::{to_repr}

///|
/// Online incremental Matrix Profile maintainer (`Stumpi`) supporting both
/// growing history (`egress = false`) and fixed-capacity sliding windows (`egress = true`).
pub struct Stumpi {
  priv window_size : Int
  priv exclusion_zone : Int
  priv egress : Bool
  priv config : StumpConfig
  priv mut step_count : Int
  priv mut buffer : Array[Double]
  priv mut valid : Array[Bool]
  priv mut flat : Array[Bool]
  priv mut means : Array[Double]
  priv mut means_lo : Array[Double]
  priv mut sigmas : Array[Double]
  priv mut profile : Array[Double]
  priv mut index : Array[Int]
  priv mut left_profile : Array[Double]
  priv mut left_index : Array[Int]
  priv mut right_profile : Array[Double]
  priv mut right_index : Array[Int]
  priv mut tail_cov : Array[Double]
  priv mut tail_cov_valid : Array[Bool]
} derive(Eq, Debug)

///|
pub extend Stumpi with Eq::{equal, not_equal}

///|
pub extend Stumpi with @debug.Debug::{to_repr}

///|
fn single_window_stats(
  buf : Array[Double],
  start : Int,
  m : Int,
  sigma_threshold : Double,
) -> (Bool, Bool, Double, Double, Double) {
  let anchor = buf[start]
  if !finite_val(anchor) {
    return (false, false, 0.0, 0.0, 0.0)
  }
  let mut count = 0
  let mut rel_mean = 0.0
  let mut m2 = 0.0
  for u in 0..<m {
    let v = buf[start + u]
    if !finite_val(v) {
      return (false, false, 0.0, 0.0, 0.0)
    }
    let x = v - anchor
    count += 1
    let delta = x - rel_mean
    rel_mean += delta / count.to_double()
    let delta2 = x - rel_mean
    m2 += delta * delta2
  }
  let m_f = m.to_double()
  let variance = if m2 > 0.0 { m2 / m_f } else { 0.0 }
  let sigma = variance.sqrt()
  let is_flat = sigma <= sigma_threshold
  let (mean_hi, mean_lo) = two_sum(anchor, rel_mean)
  (true, is_flat, mean_hi, mean_lo, if is_flat { 0.0 } else { sigma })
}

///|
fn sync_global_slot(
  profile : Array[Double],
  index : Array[Int],
  left_profile : Array[Double],
  left_index : Array[Int],
  right_profile : Array[Double],
  right_index : Array[Int],
  u : Int,
) -> Unit {
  let ld = left_profile[u]
  let li = left_index[u]
  let rd = right_profile[u]
  let ri = right_index[u]
  if li >= 0 && (ri < 0 || ld <= rd) {
    // On exact tie, left_index < u < right_index wins deterministically
    profile[u] = ld
    index[u] = li
  } else if ri >= 0 {
    profile[u] = rd
    index[u] = ri
  } else {
    profile[u] = 1.0 / 0.0
    index[u] = -1
  }
}

///|
fn window_pair_distance(
  buf : Array[Double],
  valid : Array[Bool],
  flat : Array[Bool],
  means : Array[Double],
  means_lo : Array[Double],
  sigmas : Array[Double],
  i : Int,
  j : Int,
  m : Int,
  m_f : Double,
  sqrt_m : Double,
) -> Double {
  if !valid[i] || !valid[j] {
    1.0 / 0.0
  } else if flat[i] || flat[j] {
    z_dist_from_cov(0.0, m_f, sqrt_m, flat[i], 0.0, flat[j], 0.0)
  } else {
    let cov = direct_centered_cov(
      buf,
      i,
      means[i],
      means_lo[i],
      buf,
      j,
      means[j],
      means_lo[j],
      m,
    )
    z_dist_from_cov(cov, m_f, sqrt_m, false, sigmas[i], false, sigmas[j])
  }
}

///|
/// Initialize an online streaming Matrix Profile from a warm-up time series.
pub fn Stumpi::new(
  initial_series : Array[Double],
  window_size : Int,
  egress? : Bool = false,
  config? : StumpConfig = StumpConfig::default(),
) -> Stumpi raise StumpError {
  let l = config.check_series_budget(initial_series.length(), window_size)
  if l > config.history_window_limit() {
    raise BudgetExceeded(
      "initial profile length \{l} exceeds max_history_windows \{config.history_window_limit()}",
    )
  }
  let stats = SeriesStats::prepare(initial_series, window_size, config~)
  let mp = stump(initial_series, window_size, config~)
  let buf = initial_series.copy()
  let valid = Array::make(l, false)
  let flat = Array::make(l, false)
  let means = Array::make(l, 0.0)
  let means_lo = Array::make(l, 0.0)
  let sigmas = Array::make(l, 0.0)
  for i in 0..<l {
    valid[i] = stats.valid[i]
    flat[i] = stats.flat[i]
    means[i] = stats.means[i]
    means_lo[i] = stats.means_lo[i]
    sigmas[i] = stats.sigmas[i]
  }
  let tail = l - 1
  let tail_cov = Array::make(l, 0.0)
  let tail_cov_valid = Array::make(l, false)
  if valid[tail] && !flat[tail] {
    for i in 0..<l {
      if valid[i] && !flat[i] {
        tail_cov[i] = direct_centered_cov(
          buf,
          i,
          means[i],
          means_lo[i],
          buf,
          tail,
          means[tail],
          means_lo[tail],
          window_size,
        )
        tail_cov_valid[i] = true
      }
    }
  }
  {
    window_size,
    exclusion_zone: mp.exclusion_zone(),
    egress,
    config,
    step_count: 0,
    buffer: buf,
    valid,
    flat,
    means,
    means_lo,
    sigmas,
    profile: mp.profile(),
    index: mp.index(),
    left_profile: mp.left_profile(),
    left_index: mp.left_index(),
    right_profile: mp.right_profile(),
    right_index: mp.right_index(),
    tail_cov,
    tail_cov_valid,
  }
}

///|
/// Append one new sample and incrementally update the Matrix Profile.
/// All budget checks execute before mutating internal state so rejected updates preserve snapshots.
pub fn Stumpi::update(
  self : Stumpi,
  new_value : Double,
) -> StepReport raise StumpError {
  let old_l = self.profile.length()
  let old_n = self.buffer.length()
  let m = self.window_size
  let ez = self.exclusion_zone

  if !self.egress {
    if old_n + 1 > self.config.series_length_limit() {
      raise BudgetExceeded(
        "streaming series length \{old_n + 1} exceeds max_series_length \{self.config.series_length_limit()}",
      )
    }
    if old_l + 1 > self.config.history_window_limit() {
      raise BudgetExceeded(
        "streaming windows \{old_l + 1} exceed max_history_windows \{self.config.history_window_limit()}",
      )
    }
  }
  let cand_eval = if self.egress {
    if old_l - 1 > ez {
      Int64::from_int(old_l - 1 - ez)
    } else {
      0L
    }
  } else if old_l > ez {
    Int64::from_int(old_l - ez)
  } else {
    0L
  }
  if cand_eval > self.config.pair_evaluation_limit() {
    raise BudgetExceeded(
      "streaming step evaluations \{cand_eval} exceed max_pair_evaluations \{self.config.pair_evaluation_limit()}",
    )
  }

  let inf = 1.0 / 0.0
  let m_f = m.to_double()
  let sqrt_m = m_f.sqrt()

  // Remember previous tail metadata for O(1) MPX covariance advance
  let prev_tail_idx = old_l - 1
  let prev_tail_valid = self.valid[prev_tail_idx]
  let prev_tail_flat = self.flat[prev_tail_idx]
  let prev_tail_mean_hi = self.means[prev_tail_idx]
  let prev_tail_mean_lo = self.means_lo[prev_tail_idx]
  let prev_tail_first = self.buffer[prev_tail_idx]

  let mut repairs = 0

  if !self.egress {
    self.buffer.push(new_value)
    let new_idx = old_l
    let (v_new, f_new, mean_new_hi, mean_new_lo, sigma_new) = single_window_stats(
      self.buffer,
      new_idx,
      m,
      self.config.sigma_threshold_value(),
    )
    self.valid.push(v_new)
    self.flat.push(f_new)
    self.means.push(mean_new_hi)
    self.means_lo.push(mean_new_lo)
    self.sigmas.push(sigma_new)
    self.profile.push(inf)
    self.index.push(-1)
    self.left_profile.push(inf)
    self.left_index.push(-1)
    self.right_profile.push(inf)
    self.right_index.push(-1)

    let next_tail_cov = Array::make(old_l + 1, 0.0)
    let next_tail_cov_ok = Array::make(old_l + 1, false)

    if v_new {
      let can_recur_tail = !f_new && prev_tail_valid && !prev_tail_flat
      let df_tail = if can_recur_tail {
        0.5 * (new_value - prev_tail_first)
      } else {
        0.0
      }
      let dg_tail = if can_recur_tail {
        new_value -
        mean_new_hi -
        mean_new_lo +
        (prev_tail_first - prev_tail_mean_hi - prev_tail_mean_lo)
      } else {
        0.0
      }

      for i in 0..<old_l {
        if !self.valid[i] {
          continue
        }
        let dist = if f_new || self.flat[i] {
          z_dist_from_cov(0.0, m_f, sqrt_m, self.flat[i], 0.0, f_new, 0.0)
        } else {
          let cov = if can_recur_tail &&
            i > 0 &&
            self.valid[i - 1] &&
            !self.flat[i - 1] &&
            self.tail_cov_valid[i - 1] {
            let incoming_i = self.buffer[i - 1 + m]
            let outgoing_i = self.buffer[i - 1]
            let df_i = 0.5 * (incoming_i - outgoing_i)
            let dg_i = incoming_i -
              self.means[i] -
              self.means_lo[i] +
              (outgoing_i - self.means[i - 1] - self.means_lo[i - 1])
            let prev_c = self.tail_cov[i - 1]
            let t1 = df_i * dg_tail
            let t2 = df_tail * dg_i
            let scale = m_f * self.sigmas[i] * sigma_new
            if prev_c.abs() + t1.abs() + t2.abs() > 64.0 * scale {
              direct_centered_cov(
                self.buffer,
                i,
                self.means[i],
                self.means_lo[i],
                self.buffer,
                new_idx,
                mean_new_hi,
                mean_new_lo,
                m,
              )
            } else {
              prev_c + t1 + t2
            }
          } else {
            direct_centered_cov(
              self.buffer,
              i,
              self.means[i],
              self.means_lo[i],
              self.buffer,
              new_idx,
              mean_new_hi,
              mean_new_lo,
              m,
            )
          }
          next_tail_cov[i] = cov
          next_tail_cov_ok[i] = true
          z_dist_from_cov(
            cov,
            m_f,
            sqrt_m,
            false,
            self.sigmas[i],
            false,
            sigma_new,
          )
        }
        if new_idx - i > ez {
          update_neighbor(
            self.right_profile,
            self.right_index,
            i,
            dist,
            new_idx,
          )
          sync_global_slot(
            self.profile,
            self.index,
            self.left_profile,
            self.left_index,
            self.right_profile,
            self.right_index,
            i,
          )
          update_neighbor(self.left_profile, self.left_index, new_idx, dist, i)
        }
      }
      if !f_new {
        next_tail_cov[new_idx] = m_f * sigma_new * sigma_new
        next_tail_cov_ok[new_idx] = true
      }
      sync_global_slot(
        self.profile,
        self.index,
        self.left_profile,
        self.left_index,
        self.right_profile,
        self.right_index,
        new_idx,
      )
    }

    self.tail_cov = next_tail_cov
    self.tail_cov_valid = next_tail_cov_ok
  } else {
    // Fixed-length sliding window (egress = true): evict oldest sample & window 0
    let new_buf = Array::make(old_n, 0.0)
    for k in 0..<(old_n - 1) {
      new_buf[k] = self.buffer[k + 1]
    }
    new_buf[old_n - 1] = new_value

    let new_idx = old_l - 1
    let (v_new, f_new, mean_new_hi, mean_new_lo, sigma_new) = single_window_stats(
      new_buf,
      new_idx,
      m,
      self.config.sigma_threshold_value(),
    )

    let next_valid = Array::make(old_l, false)
    let next_flat = Array::make(old_l, false)
    let next_means = Array::make(old_l, 0.0)
    let next_means_lo = Array::make(old_l, 0.0)
    let next_sigmas = Array::make(old_l, 0.0)
    let next_lp = Array::make(old_l, inf)
    let next_li = Array::make(old_l, -1)
    let next_rp = Array::make(old_l, inf)
    let next_ri = Array::make(old_l, -1)
    let next_p = Array::make(old_l, inf)
    let next_i = Array::make(old_l, -1)

    for u in 0..<(old_l - 1) {
      next_valid[u] = self.valid[u + 1]
      next_flat[u] = self.flat[u + 1]
      next_means[u] = self.means[u + 1]
      next_means_lo[u] = self.means_lo[u + 1]
      next_sigmas[u] = self.sigmas[u + 1]

      // Right neighbor of old (u + 1) was strictly > u + 1 >= 1, so never 0
      let old_ri = self.right_index[u + 1]
      if old_ri >= 1 {
        next_rp[u] = self.right_profile[u + 1]
        next_ri[u] = old_ri - 1
      }

      // Left neighbor of old (u + 1): if it was 0, it got evicted and needs repair
      let old_li = self.left_index[u + 1]
      if old_li > 0 {
        next_lp[u] = self.left_profile[u + 1]
        next_li[u] = old_li - 1
      } else if old_li == 0 {
        repairs += 1
      }
    }
    next_valid[new_idx] = v_new
    next_flat[new_idx] = f_new
    next_means[new_idx] = mean_new_hi
    next_means_lo[new_idx] = mean_new_lo
    next_sigmas[new_idx] = sigma_new

    // Repair any slot whose left nearest neighbor was the evicted window 0
    for u in 0..<(old_l - 1) {
      if self.left_index[u + 1] == 0 && next_valid[u] {
        let max_v = u - ez
        let mut v = 0
        while v < max_v {
          let d = window_pair_distance(
            new_buf, next_valid, next_flat, next_means, next_means_lo, next_sigmas,
            v, u, m, m_f, sqrt_m,
          )
          if finite_val(d) {
            update_neighbor(next_lp, next_li, u, d, v)
          }
          v += 1
        }
      }
    }

    let next_tail_cov = Array::make(old_l, 0.0)
    let next_tail_cov_ok = Array::make(old_l, false)

    if v_new {
      let can_recur_tail = !f_new && prev_tail_valid && !prev_tail_flat
      let df_tail = if can_recur_tail {
        0.5 * (new_value - prev_tail_first)
      } else {
        0.0
      }
      let dg_tail = if can_recur_tail {
        new_value -
        mean_new_hi -
        mean_new_lo +
        (prev_tail_first - prev_tail_mean_hi - prev_tail_mean_lo)
      } else {
        0.0
      }

      // New index u corresponds to old index (u + 1), so MPX advances from old index u!
      for u in 0..<new_idx {
        if !next_valid[u] {
          continue
        }
        let dist = if f_new || next_flat[u] {
          z_dist_from_cov(0.0, m_f, sqrt_m, next_flat[u], 0.0, f_new, 0.0)
        } else {
          let cov = if can_recur_tail &&
            self.valid[u] &&
            !self.flat[u] &&
            self.tail_cov_valid[u] {
            let incoming_u = self.buffer[u + m]
            let outgoing_u = self.buffer[u]
            let df_u = 0.5 * (incoming_u - outgoing_u)
            let dg_u = incoming_u -
              next_means[u] -
              next_means_lo[u] +
              (outgoing_u - self.means[u] - self.means_lo[u])
            let prev_c = self.tail_cov[u]
            let t1 = df_u * dg_tail
            let t2 = df_tail * dg_u
            let scale = m_f * next_sigmas[u] * sigma_new
            if prev_c.abs() + t1.abs() + t2.abs() > 64.0 * scale {
              direct_centered_cov(
                new_buf,
                u,
                next_means[u],
                next_means_lo[u],
                new_buf,
                new_idx,
                mean_new_hi,
                mean_new_lo,
                m,
              )
            } else {
              prev_c + t1 + t2
            }
          } else {
            direct_centered_cov(
              new_buf,
              u,
              next_means[u],
              next_means_lo[u],
              new_buf,
              new_idx,
              mean_new_hi,
              mean_new_lo,
              m,
            )
          }
          next_tail_cov[u] = cov
          next_tail_cov_ok[u] = true
          z_dist_from_cov(
            cov,
            m_f,
            sqrt_m,
            false,
            next_sigmas[u],
            false,
            sigma_new,
          )
        }
        if new_idx - u > ez {
          update_neighbor(next_rp, next_ri, u, dist, new_idx)
          update_neighbor(next_lp, next_li, new_idx, dist, u)
        }
      }
      if !f_new {
        next_tail_cov[new_idx] = m_f * sigma_new * sigma_new
        next_tail_cov_ok[new_idx] = true
      }
    }

    for u in 0..<old_l {
      sync_global_slot(next_p, next_i, next_lp, next_li, next_rp, next_ri, u)
    }

    self.buffer = new_buf
    self.valid = next_valid
    self.flat = next_flat
    self.means = next_means
    self.means_lo = next_means_lo
    self.sigmas = next_sigmas
    self.profile = next_p
    self.index = next_i
    self.left_profile = next_lp
    self.left_index = next_li
    self.right_profile = next_rp
    self.right_index = next_ri
    self.tail_cov = next_tail_cov
    self.tail_cov_valid = next_tail_cov_ok
  }

  self.step_count += 1
  let last = self.profile.length() - 1
  {
    step_count: self.step_count,
    profile_length: self.profile.length(),
    latest_distance: self.profile[last],
    latest_index: self.index[last],
    latest_left_distance: self.left_profile[last],
    latest_left_index: self.left_index[last],
    evicted_repairs: repairs,
  }
}

///|
pub fn Stumpi::snapshot(self : Stumpi) -> MatrixProfile {
  let mut v_cnt = 0
  let mut f_cnt = 0
  for i in 0..<self.valid.length() {
    if self.valid[i] {
      v_cnt += 1
    }
    if self.flat[i] {
      f_cnt += 1
    }
  }
  {
    window_size: self.window_size,
    exclusion_zone: self.exclusion_zone,
    profile: self.profile.copy(),
    index: self.index.copy(),
    left_profile: self.left_profile.copy(),
    left_index: self.left_index.copy(),
    right_profile: self.right_profile.copy(),
    right_index: self.right_index.copy(),
    valid_windows: v_cnt,
    flat_windows: f_cnt,
    evaluated_pairs: 0L,
  }
}

///|
pub fn Stumpi::buffer(self : Stumpi) -> Array[Double] {
  self.buffer.copy()
}

///|
pub fn Stumpi::window_size(self : Stumpi) -> Int {
  self.window_size
}

///|
pub fn Stumpi::egress(self : Stumpi) -> Bool {
  self.egress
}

///|
pub fn Stumpi::step_count(self : Stumpi) -> Int {
  self.step_count
}

///|
pub fn StepReport::step_count(self : StepReport) -> Int {
  self.step_count
}

///|
pub fn StepReport::profile_length(self : StepReport) -> Int {
  self.profile_length
}

///|
pub fn StepReport::latest_distance(self : StepReport) -> Double {
  self.latest_distance
}

///|
pub fn StepReport::latest_index(self : StepReport) -> Int {
  self.latest_index
}

///|
pub fn StepReport::latest_left_distance(self : StepReport) -> Double {
  self.latest_left_distance
}

///|
pub fn StepReport::latest_left_index(self : StepReport) -> Int {
  self.latest_left_index
}

///|
pub fn StepReport::evicted_repairs(self : StepReport) -> Int {
  self.evicted_repairs
}
