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
/// growing history (`egress = false`) and zero-allocation in-place sliding windows (`egress = true`).
pub struct Stumpi {
  priv window_size : Int
  priv exclusion_zone : Int
  priv egress : Bool
  priv config : StumpConfig
  priv mut step_count : Int
  priv mut evaluated_pairs : Int64
  priv buffer : Array[Double]
  priv valid : Array[Bool]
  priv flat : Array[Bool]
  priv means : Array[Double]
  priv means_lo : Array[Double]
  priv sigmas : Array[Double]
  priv profile : Array[Double]
  priv index : Array[Int]
  priv left_profile : Array[Double]
  priv left_index : Array[Int]
  priv right_profile : Array[Double]
  priv right_index : Array[Int]
  priv mut tail_cov : Array[Double]
  priv mut tail_cov_valid : Array[Bool]
  priv mut tail_cov_scratch : Array[Double]
  priv mut tail_cov_ok_scratch : Array[Bool]
  priv needs_repair : Array[Bool]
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
  if !finite_val(rel_mean) || !finite_val(m2) || !finite_val(variance) {
    return safe_window_stats_scaled(buf, start, m, sigma_threshold)
  }
  let sigma = variance.sqrt()
  let is_flat = sigma <= sigma_threshold
  let (mean_hi, mean_lo) = two_sum(anchor, rel_mean)
  if !finite_val(mean_hi) || !finite_val(mean_lo) {
    return safe_window_stats_scaled(buf, start, m, sigma_threshold)
  }
  (true, is_flat, mean_hi, mean_lo, if is_flat { 0.0 } else { sigma })
}

///|
fn incoming_tail_stats_scaled(
  buf : Array[Double],
  start : Int,
  m : Int,
  new_value : Double,
  sigma_threshold : Double,
) -> (Bool, Bool, Double, Double, Double) {
  let mut max_abs = new_value.abs()
  if !finite_val(new_value) {
    return (false, false, 0.0, 0.0, 0.0)
  }
  for u in 0..<(m - 1) {
    let v = buf[start + u]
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
  let s_anc = buf[start] / max_abs
  let mut count = 0
  let mut s_rel_mean = 0.0
  let mut s_m2 = 0.0
  for u in 0..<(m - 1) {
    let x = buf[start + u] / max_abs - s_anc
    count += 1
    let delta = x - s_rel_mean
    s_rel_mean += delta / count.to_double()
    let delta2 = x - s_rel_mean
    s_m2 += delta * delta2
  }
  let x_last = new_value / max_abs - s_anc
  count += 1
  let d1 = x_last - s_rel_mean
  s_rel_mean += d1 / count.to_double()
  let d2 = x_last - s_rel_mean
  s_m2 += d1 * d2
  let m_f = m.to_double()
  let scaled_var = if s_m2 > 0.0 { s_m2 / m_f } else { 0.0 }
  let sigma = scaled_var.sqrt() * max_abs
  let is_flat = sigma <= sigma_threshold
  let mean_hi = (s_anc + s_rel_mean) * max_abs
  (true, is_flat, mean_hi, 0.0, if is_flat { 0.0 } else { sigma })
}

///|
/// Compute stats for the incoming tail window `[buf[start .. start+m-2], new_value]` without mutating `buf`.
fn incoming_tail_stats(
  buf : Array[Double],
  start : Int,
  m : Int,
  new_value : Double,
  sigma_threshold : Double,
) -> (Bool, Bool, Double, Double, Double) {
  let anchor = buf[start]
  if !finite_val(anchor) || !finite_val(new_value) {
    return (false, false, 0.0, 0.0, 0.0)
  }
  let mut count = 0
  let mut rel_mean = 0.0
  let mut m2 = 0.0
  for u in 0..<(m - 1) {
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
  let x_last = new_value - anchor
  count += 1
  let d1 = x_last - rel_mean
  rel_mean += d1 / count.to_double()
  let d2 = x_last - rel_mean
  m2 += d1 * d2
  let m_f = m.to_double()
  let variance = if m2 > 0.0 { m2 / m_f } else { 0.0 }
  if !finite_val(rel_mean) || !finite_val(m2) || !finite_val(variance) {
    return incoming_tail_stats_scaled(buf, start, m, new_value, sigma_threshold)
  }
  let sigma = variance.sqrt()
  let is_flat = sigma <= sigma_threshold
  let (mean_hi, mean_lo) = two_sum(anchor, rel_mean)
  if !finite_val(mean_hi) || !finite_val(mean_lo) {
    return incoming_tail_stats_scaled(buf, start, m, new_value, sigma_threshold)
  }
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
    let corr = direct_corr(
      buf,
      i,
      means[i],
      means_lo[i],
      sigmas[i],
      buf,
      j,
      means[j],
      means_lo[j],
      sigmas[j],
      m,
    )
    corr_to_z_dist(corr, m_f)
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
  let valid = stats.valid.copy()
  let flat = stats.flat.copy()
  let means = stats.means.copy()
  let means_lo = stats.means_lo.copy()
  let sigmas = stats.sigmas.copy()
  let tail = l - 1
  let tail_cov = Array::make(l, 0.0)
  let tail_cov_valid = Array::make(l, false)
  if valid[tail] && !flat[tail] && sigmas[tail] <= 1.0e140 {
    for i in 0..<l {
      if valid[i] && !flat[i] && sigmas[i] <= 1.0e140 {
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
    evaluated_pairs: mp.evaluated_pairs(),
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
    tail_cov_scratch: Array::make(l, 0.0),
    tail_cov_ok_scratch: Array::make(l, false),
    needs_repair: Array::make(l, false),
  }
}

///|
/// Append one new sample and incrementally update the Matrix Profile.
/// All budget checks execute before mutating internal state so rejected updates preserve snapshots.
/// In `egress = true` mode, active buffers shift in-place with zero per-step heap allocations.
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

  let prev_tail_idx = old_l - 1
  let prev_tail_valid = self.valid[prev_tail_idx]
  let prev_tail_flat = self.flat[prev_tail_idx]
  let prev_tail_mean_hi = self.means[prev_tail_idx]
  let prev_tail_mean_lo = self.means_lo[prev_tail_idx]
  let prev_tail_first = self.buffer[prev_tail_idx]

  let mut repairs = 0
  let force_reanchor = (self.step_count + 1) % 256 == 0
  let mut step_evals = 0L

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
    self.tail_cov_scratch.push(0.0)
    self.tail_cov_ok_scratch.push(false)
    self.needs_repair.push(false)

    let next_cov = self.tail_cov_scratch
    let next_ok = self.tail_cov_ok_scratch
    for k in 0..<=old_l {
      next_cov[k] = 0.0
      next_ok[k] = false
    }

    if v_new {
      let new_huge = sigma_new > 1.0e140
      let can_recur_tail = !force_reanchor &&
        !f_new &&
        !new_huge &&
        prev_tail_valid &&
        !prev_tail_flat &&
        self.sigmas[prev_tail_idx] <= 1.0e140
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
        } else if new_huge || self.sigmas[i] > 1.0e140 {
          let corr = direct_corr(
            self.buffer,
            i,
            self.means[i],
            self.means_lo[i],
            self.sigmas[i],
            self.buffer,
            new_idx,
            mean_new_hi,
            mean_new_lo,
            sigma_new,
            m,
          )
          corr_to_z_dist(corr, m_f)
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
            let cand_c = prev_c + t1 + t2
            if !finite_val(cand_c) ||
              !finite_val(scale) ||
              !(prev_c.abs() + t1.abs() + t2.abs() <= 64.0 * scale) {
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
              cand_c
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
          next_cov[i] = cov
          next_ok[i] = true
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
          step_evals += 1L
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
      if !f_new && !new_huge {
        next_cov[new_idx] = m_f * sigma_new * sigma_new
        next_ok[new_idx] = true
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

    self.tail_cov.push(0.0)
    self.tail_cov_valid.push(false)
    let prev_cov_arr = self.tail_cov
    let prev_ok_arr = self.tail_cov_valid
    self.tail_cov = next_cov
    self.tail_cov_valid = next_ok
    self.tail_cov_scratch = prev_cov_arr
    self.tail_cov_ok_scratch = prev_ok_arr
  } else {
    // Zero-allocation in-place sliding window (egress = true)
    let new_idx = old_l - 1
    let (v_new, f_new, mean_new_hi, mean_new_lo, sigma_new) = incoming_tail_stats(
      self.buffer,
      old_n - m + 1,
      m,
      new_value,
      self.config.sigma_threshold_value(),
    )
    let new_huge = sigma_new > 1.0e140

    let next_cov = self.tail_cov_scratch
    let next_ok = self.tail_cov_ok_scratch
    for u in 0..<old_l {
      next_cov[u] = 0.0
      next_ok[u] = false
    }

    // Phase 1: advance MPX tail covariances using pre-shift buffer & means (re-anchors every 256 steps)
    if !force_reanchor &&
      v_new &&
      !f_new &&
      !new_huge &&
      prev_tail_valid &&
      !prev_tail_flat &&
      self.sigmas[prev_tail_idx] <= 1.0e140 {
      let df_tail = 0.5 * (new_value - prev_tail_first)
      let dg_tail = new_value -
        mean_new_hi -
        mean_new_lo +
        (prev_tail_first - prev_tail_mean_hi - prev_tail_mean_lo)
      for u in 0..<new_idx {
        if self.valid[u + 1] &&
          !self.flat[u + 1] &&
          self.sigmas[u + 1] <= 1.0e140 &&
          self.valid[u] &&
          !self.flat[u] &&
          self.tail_cov_valid[u] {
          let incoming_u = self.buffer[u + m]
          let outgoing_u = self.buffer[u]
          let df_u = 0.5 * (incoming_u - outgoing_u)
          let dg_u = incoming_u -
            self.means[u + 1] -
            self.means_lo[u + 1] +
            (outgoing_u - self.means[u] - self.means_lo[u])
          let prev_c = self.tail_cov[u]
          let t1 = df_u * dg_tail
          let t2 = df_tail * dg_u
          let scale = m_f * self.sigmas[u + 1] * sigma_new
          let cand_c = prev_c + t1 + t2
          if finite_val(cand_c) &&
            finite_val(scale) &&
            prev_c.abs() + t1.abs() + t2.abs() <= 64.0 * scale {
            next_cov[u] = cand_c
            next_ok[u] = true
          }
        }
      }
    }

    // Phase 2: shift active buffers in-place and mark evicted left-neighbor repairs
    for k in 0..<(old_n - 1) {
      self.buffer[k] = self.buffer[k + 1]
    }
    self.buffer[old_n - 1] = new_value

    for u in 0..<new_idx {
      self.valid[u] = self.valid[u + 1]
      self.flat[u] = self.flat[u + 1]
      self.means[u] = self.means[u + 1]
      self.means_lo[u] = self.means_lo[u + 1]
      self.sigmas[u] = self.sigmas[u + 1]

      let old_ri = self.right_index[u + 1]
      if old_ri >= 1 {
        self.right_profile[u] = self.right_profile[u + 1]
        self.right_index[u] = old_ri - 1
      } else {
        self.right_profile[u] = inf
        self.right_index[u] = -1
      }

      let old_li = self.left_index[u + 1]
      if old_li > 0 {
        self.left_profile[u] = self.left_profile[u + 1]
        self.left_index[u] = old_li - 1
        self.needs_repair[u] = false
      } else {
        self.left_profile[u] = inf
        self.left_index[u] = -1
        if old_li == 0 {
          self.needs_repair[u] = true
          repairs += 1
        } else {
          self.needs_repair[u] = false
        }
      }
    }
    self.valid[new_idx] = v_new
    self.flat[new_idx] = f_new
    self.means[new_idx] = mean_new_hi
    self.means_lo[new_idx] = mean_new_lo
    self.sigmas[new_idx] = sigma_new
    self.left_profile[new_idx] = inf
    self.left_index[new_idx] = -1
    self.right_profile[new_idx] = inf
    self.right_index[new_idx] = -1
    self.needs_repair[new_idx] = false

    // Phase 3: repair any slot whose previous left nearest neighbor was evicted window 0
    for u in 0..<new_idx {
      if self.needs_repair[u] {
        self.needs_repair[u] = false
        if self.valid[u] {
          let max_v = u - ez
          let mut v = 0
          while v < max_v {
            if self.valid[v] {
              step_evals += 1L
            }
            let d = window_pair_distance(
              self.buffer,
              self.valid,
              self.flat,
              self.means,
              self.means_lo,
              self.sigmas,
              v,
              u,
              m,
              m_f,
              sqrt_m,
            )
            if finite_val(d) {
              update_neighbor(self.left_profile, self.left_index, u, d, v)
            }
            v += 1
          }
        }
      }
    }

    // Phase 4: update neighbors against newly formed tail window
    if v_new {
      for u in 0..<new_idx {
        if !self.valid[u] {
          continue
        }
        let dist = if f_new || self.flat[u] {
          z_dist_from_cov(0.0, m_f, sqrt_m, self.flat[u], 0.0, f_new, 0.0)
        } else if new_huge || self.sigmas[u] > 1.0e140 {
          let corr = direct_corr(
            self.buffer,
            u,
            self.means[u],
            self.means_lo[u],
            self.sigmas[u],
            self.buffer,
            new_idx,
            mean_new_hi,
            mean_new_lo,
            sigma_new,
            m,
          )
          corr_to_z_dist(corr, m_f)
        } else {
          let cov = if next_ok[u] {
            next_cov[u]
          } else {
            let c = direct_centered_cov(
              self.buffer,
              u,
              self.means[u],
              self.means_lo[u],
              self.buffer,
              new_idx,
              mean_new_hi,
              mean_new_lo,
              m,
            )
            next_cov[u] = c
            next_ok[u] = true
            c
          }
          z_dist_from_cov(
            cov,
            m_f,
            sqrt_m,
            false,
            self.sigmas[u],
            false,
            sigma_new,
          )
        }
        if new_idx - u > ez {
          step_evals += 1L
          update_neighbor(
            self.right_profile,
            self.right_index,
            u,
            dist,
            new_idx,
          )
          update_neighbor(self.left_profile, self.left_index, new_idx, dist, u)
        }
      }
      if !f_new && !new_huge {
        next_cov[new_idx] = m_f * sigma_new * sigma_new
        next_ok[new_idx] = true
      }
    }

    for u in 0..<old_l {
      sync_global_slot(
        self.profile,
        self.index,
        self.left_profile,
        self.left_index,
        self.right_profile,
        self.right_index,
        u,
      )
    }

    let prev_cov_arr = self.tail_cov
    let prev_ok_arr = self.tail_cov_valid
    self.tail_cov = next_cov
    self.tail_cov_valid = next_ok
    self.tail_cov_scratch = prev_cov_arr
    self.tail_cov_ok_scratch = prev_ok_arr
  }

  self.step_count += 1
  self.evaluated_pairs += step_evals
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
    evaluated_pairs: self.evaluated_pairs,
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
