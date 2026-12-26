///|
/// A discovered non-overlapping motif pair and its radius-matched occurrences.
pub struct MotifGroup {
  priv primary_a : Int
  priv primary_b : Int
  priv distance : Double
  priv occurrences : Array[Int]
  priv occurrence_distances : Array[Double]
} derive(Eq, Debug)

///|
pub extend MotifGroup with Eq::{equal, not_equal}

///|
pub extend MotifGroup with @debug.Debug::{to_repr}

///|
pub struct MotifReport {
  priv motifs : Array[MotifGroup]
  priv exclusion_zone : Int
  priv stop_reason : StopReason
} derive(Eq, Debug)

///|
pub extend MotifReport with Eq::{equal, not_equal}

///|
pub extend MotifReport with @debug.Debug::{to_repr}

///|
/// A discovered anomalous subsequence (discord) with maximal finite nearest-neighbor distance.
pub struct DiscordItem {
  priv index : Int
  priv nearest_neighbor_index : Int
  priv distance : Double
} derive(Eq, Debug)

///|
pub extend DiscordItem with Eq::{equal, not_equal}

///|
pub extend DiscordItem with @debug.Debug::{to_repr}

///|
pub struct DiscordReport {
  priv discords : Array[DiscordItem]
  priv exclusion_zone : Int
  priv skipped_invalid : Int
  priv stop_reason : StopReason
} derive(Eq, Debug)

///|
pub extend DiscordReport with Eq::{equal, not_equal}

///|
pub extend DiscordReport with @debug.Debug::{to_repr}

///|
fn apply_exclusion_mask(masked : Array[Bool], center : Int, ez : Int) -> Unit {
  let len = masked.length()
  let lo = if center - ez > 0 { center - ez } else { 0 }
  let hi = if center + ez < len - 1 { center + ez } else { len - 1 }
  let mut idx = lo
  while idx <= hi {
    masked[idx] = true
    idx += 1
  }
}

///|
/// Extract up to `k` non-overlapping motif pairs and optional radius occurrences.
pub fn top_motifs(
  mp : MatrixProfile,
  series : Array[Double],
  k : Int,
  max_distance? : Double = 1.0 / 0.0,
  max_matches? : Int = 10,
  radius_ratio? : Double = 2.0,
  config? : StumpConfig = StumpConfig::default(),
) -> MotifReport raise StumpError {
  if k < 1 {
    raise InvalidArgument("k must be at least 1")
  }
  if max_matches < 2 {
    raise InvalidArgument("max_matches must be at least 2")
  }
  if max_distance.is_nan() || max_distance < 0.0 {
    raise InvalidArgument("max_distance must be non-negative")
  }
  if !finite_val(radius_ratio) || radius_ratio < 1.0 {
    raise InvalidArgument("radius_ratio must be finite and >= 1.0")
  }
  let m = mp.window_size()
  let l = mp.length()
  if series.length() - m + 1 != l {
    raise InvalidArgument(
      "series length \{series.length()} does not match MatrixProfile length \{l} for window \{m}",
    )
  }
  let ez = mp.exclusion_zone()
  let prof = mp.profile()
  let nn = mp.index()
  let masked = Array::make(l, false)
  for i in 0..<l {
    if !finite_val(prof[i]) || nn[i] < 0 {
      masked[i] = true
    }
  }

  let inf = 1.0 / 0.0
  let groups : Array[MotifGroup] = []
  while groups.length() < k {
    let mut seed = -1
    let mut best_d = inf
    for i in 0..<l {
      if !masked[i] && prof[i] <= max_distance && prof[i] < best_d {
        best_d = prof[i]
        seed = i
      }
    }
    if seed < 0 {
      break
    }

    let q : Array[Double] = []
    for u in 0..<m {
      q.push(series[seed + u])
    }
    let dp = distance_profile(q, series, config~).distances()
    let local_mask = masked.copy()
    apply_exclusion_mask(local_mask, seed, ez)

    let mut partner = -1
    let mut partner_d = inf
    for j in 0..<l {
      if !local_mask[j] && finite_val(dp[j]) && dp[j] < partner_d {
        partner_d = dp[j]
        partner = j
      }
    }
    if partner < 0 || partner_d > max_distance {
      // Mask this seed so we don't spin if all its valid partners were already masked
      masked[seed] = true
      continue
    }

    let occ_idx : Array[Int] = [seed, partner]
    let occ_dist : Array[Double] = [0.0, partner_d]
    apply_exclusion_mask(local_mask, partner, ez)
    apply_exclusion_mask(masked, seed, ez)
    apply_exclusion_mask(masked, partner, ez)

    let radius_cap = {
      let scaled = if partner_d <= 0.0 {
        1.0e-7
      } else {
        partner_d * radius_ratio
      }
      if scaled < max_distance {
        scaled
      } else {
        max_distance
      }
    }

    while occ_idx.length() < max_matches {
      let mut next_j = -1
      let mut next_d = inf
      for j in 0..<l {
        if !local_mask[j] &&
          finite_val(dp[j]) &&
          dp[j] <= radius_cap &&
          dp[j] < next_d {
          next_d = dp[j]
          next_j = j
        }
      }
      if next_j < 0 {
        break
      }
      occ_idx.push(next_j)
      occ_dist.push(next_d)
      apply_exclusion_mask(local_mask, next_j, ez)
      apply_exclusion_mask(masked, next_j, ez)
    }

    let (pa, pb) = if seed < partner {
      (seed, partner)
    } else {
      (partner, seed)
    }
    groups.push({
      primary_a: pa,
      primary_b: pb,
      distance: partner_d,
      occurrences: occ_idx,
      occurrence_distances: occ_dist,
    })
  }

  let stop = if groups.length() == k {
    TargetKReached
  } else {
    ExhaustedCandidates
  }
  { motifs: groups, exclusion_zone: ez, stop_reason: stop, }
}

///|
/// Extract up to `k` non-overlapping discords (valid windows with largest nearest-neighbor distance).
/// Windows invalidated by `NaN`/`Infinity` are skipped and counted in `skipped_invalid`.
pub fn top_discords(
  mp : MatrixProfile,
  k : Int,
  min_separation? : Int? = None,
) -> DiscordReport raise StumpError {
  if k < 1 {
    raise InvalidArgument("k must be at least 1")
  }
  let sep = match min_separation {
    Some(s) => {
      if s < 0 {
        raise InvalidArgument("min_separation must be non-negative")
      }
      s
    }
    None => mp.exclusion_zone()
  }

  let l = mp.length()
  let prof = mp.profile()
  let nn = mp.index()
  let masked = Array::make(l, false)
  let mut skipped = 0
  for i in 0..<l {
    if !finite_val(prof[i]) || nn[i] < 0 {
      masked[i] = true
      skipped += 1
    }
  }

  let items : Array[DiscordItem] = []
  while items.length() < k {
    let mut best_i = -1
    let mut best_d = -1.0
    for i in 0..<l {
      if !masked[i] && prof[i] > best_d {
        best_d = prof[i]
        best_i = i
      }
    }
    if best_i < 0 {
      break
    }
    items.push({
      index: best_i,
      nearest_neighbor_index: nn[best_i],
      distance: best_d,
    })
    apply_exclusion_mask(masked, best_i, sep)
  }

  let stop = if items.length() == k {
    TargetKReached
  } else {
    ExhaustedCandidates
  }
  {
    discords: items,
    exclusion_zone: sep,
    skipped_invalid: skipped,
    stop_reason: stop,
  }
}

///|
pub fn MotifGroup::primary_pair(self : MotifGroup) -> (Int, Int) {
  (self.primary_a, self.primary_b)
}

///|
pub fn MotifGroup::distance(self : MotifGroup) -> Double {
  self.distance
}

///|
pub fn MotifGroup::occurrences(self : MotifGroup) -> Array[Int] {
  self.occurrences.copy()
}

///|
pub fn MotifGroup::occurrence_distances(self : MotifGroup) -> Array[Double] {
  self.occurrence_distances.copy()
}

///|
pub fn MotifReport::motifs(self : MotifReport) -> Array[MotifGroup] {
  self.motifs.copy()
}

///|
pub fn MotifReport::exclusion_zone(self : MotifReport) -> Int {
  self.exclusion_zone
}

///|
pub fn MotifReport::stop_reason(self : MotifReport) -> StopReason {
  self.stop_reason
}

///|
pub fn DiscordItem::index(self : DiscordItem) -> Int {
  self.index
}

///|
pub fn DiscordItem::nearest_neighbor_index(self : DiscordItem) -> Int {
  self.nearest_neighbor_index
}

///|
pub fn DiscordItem::distance(self : DiscordItem) -> Double {
  self.distance
}

///|
pub fn DiscordReport::discords(self : DiscordReport) -> Array[DiscordItem] {
  self.discords.copy()
}

///|
pub fn DiscordReport::exclusion_zone(self : DiscordReport) -> Int {
  self.exclusion_zone
}

///|
pub fn DiscordReport::skipped_invalid(self : DiscordReport) -> Int {
  self.skipped_invalid
}

///|
pub fn DiscordReport::stop_reason(self : DiscordReport) -> StopReason {
  self.stop_reason
}
