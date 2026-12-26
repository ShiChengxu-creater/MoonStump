///|
/// Semantic regime segmentation output produced by `fluss` (Corrected Arc Crossings).
pub struct FlussResult {
  priv arc_counts : Array[Int]
  priv ideal_arc_curve : Array[Double]
  priv cac : Array[Double]
  priv regime_locations : Array[Int]
  priv exclusion_zone : Int
  priv stop_reason : StopReason
} derive(Eq, Debug)

///|
pub extend FlussResult with Eq::{equal, not_equal}

///|
pub extend FlussResult with @debug.Debug::{to_repr}

///|
/// Compute the Corrected Arc Curve (`CAC`) and extract up to `num_regimes - 1` regime change boundaries.
/// If `custom_iac` is supplied (e.g., from upstream `stumpy._iac`), it is used directly as the baseline.
pub fn fluss(
  mp_index : Array[Int],
  subseq_len : Int,
  num_regimes : Int,
  excl_factor? : Int = 5,
  custom_iac? : Array[Double]? = None,
) -> FlussResult raise StumpError {
  let n = mp_index.length()
  if n < 3 {
    raise InvalidWindow("mp_index length \{n} must be at least 3")
  }
  if subseq_len < 2 || subseq_len >= n {
    raise InvalidWindow(
      "subseq_len \{subseq_len} must satisfy 2 <= subseq_len < \{n}",
    )
  }
  if num_regimes < 2 {
    raise InvalidArgument(
      "num_regimes \{num_regimes} must be at least 2 (producing num_regimes - 1 boundaries)",
    )
  }
  if excl_factor < 1 {
    raise InvalidArgument("excl_factor \{excl_factor} must be at least 1")
  }
  match custom_iac {
    Some(arr) => {
      if arr.length() != n {
        raise InvalidArgument(
          "custom_iac length \{arr.length()} does not match mp_index length \{n}",
        )
      }
      for k, v in arr {
        if !finite_val(v) || v < 0.0 {
          raise InvalidArgument(
            "custom_iac contains negative or non-finite value at index \{k}",
          )
        }
      }
    }
    None => ()
  }

  let diff = Array::make(n + 1, 0)
  let mut valid_arcs = 0
  for i in 0..<n {
    let j = mp_index[i]
    if j == -1 {
      continue
    }
    if j < -1 || j >= n {
      raise InvalidArgument(
        "mp_index[\{i}] = \{j} is out of bounds for profile length \{n}",
      )
    }
    if i != j {
      let lo = if i < j { i } else { j }
      let hi = if i < j { j } else { i }
      diff[lo] += 1
      diff[hi] -= 1
      valid_arcs += 1
    }
  }

  let arc_counts = Array::make(n, 0)
  let mut running = 0
  for k in 0..<n {
    running += diff[k]
    arc_counts[k] = running
  }

  let iac = match custom_iac {
    Some(arr) => arr.copy()
    None => {
      let out = Array::make(n, 0.0)
      let scale = valid_arcs.to_double() / n.to_double()
      let denom = (n - 1).to_double()
      for k in 0..<(n - 1) {
        let left = (k + 1).to_double()
        let right = (n - 1 - k).to_double()
        out[k] = scale * (2.0 * left * right / denom)
      }
      out
    }
  }

  let ez = subseq_len * excl_factor
  let cac = Array::make(n, 1.0)
  let masked = Array::make(n, false)
  for k in 0..<n {
    if k < ez || k >= n - ez || iac[k] <= 0.0 {
      cac[k] = 1.0
      masked[k] = true
    } else {
      let ratio = arc_counts[k].to_double() / iac[k]
      cac[k] = if ratio >= 1.0 {
        1.0
      } else if ratio <= 0.0 {
        0.0
      } else {
        ratio
      }
    }
  }

  let target_boundaries = num_regimes - 1
  let locations : Array[Int] = []
  while locations.length() < target_boundaries {
    let mut best_k = -1
    let mut best_val = 2.0
    for k in 0..<n {
      if !masked[k] && cac[k] < best_val {
        best_val = cac[k]
        best_k = k
      }
    }
    if best_k < 0 {
      break
    }
    locations.push(best_k)
    // Mask [best_k - ez, best_k + ez) matching STUMPY _rea regime exclusion window
    let lo = if best_k - ez > 0 { best_k - ez } else { 0 }
    let hi = if best_k + ez < n { best_k + ez } else { n }
    let mut u = lo
    while u < hi {
      masked[u] = true
      u += 1
    }
  }

  let stop = if locations.length() == target_boundaries {
    TargetKReached
  } else {
    ExhaustedCandidates
  }
  {
    arc_counts,
    ideal_arc_curve: iac,
    cac,
    regime_locations: locations,
    exclusion_zone: ez,
    stop_reason: stop,
  }
}

///|
/// Convenience method running `fluss` directly on a computed `MatrixProfile`.
pub fn MatrixProfile::fluss(
  self : MatrixProfile,
  num_regimes : Int,
  subseq_len? : Int? = None,
  excl_factor? : Int = 5,
  custom_iac? : Array[Double]? = None,
) -> FlussResult raise StumpError {
  let l_win = match subseq_len {
    Some(v) => v
    None => self.window_size
  }
  fluss(self.index, l_win, num_regimes, excl_factor~, custom_iac~)
}

///|
pub fn FlussResult::arc_counts(self : FlussResult) -> Array[Int] {
  self.arc_counts.copy()
}

///|
pub fn FlussResult::ideal_arc_curve(self : FlussResult) -> Array[Double] {
  self.ideal_arc_curve.copy()
}

///|
pub fn FlussResult::cac(self : FlussResult) -> Array[Double] {
  self.cac.copy()
}

///|
pub fn FlussResult::regime_locations(self : FlussResult) -> Array[Int] {
  self.regime_locations.copy()
}

///|
pub fn FlussResult::exclusion_zone(self : FlussResult) -> Int {
  self.exclusion_zone
}

///|
pub fn FlussResult::stop_reason(self : FlussResult) -> StopReason {
  self.stop_reason
}
