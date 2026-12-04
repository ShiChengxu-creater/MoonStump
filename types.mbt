///|
/// Structured error contract for all MoonStump entry points.
pub(all) suberror StumpError {
  InvalidWindow(String)
  InvalidArgument(String)
  BudgetExceeded(String)
} derive(Eq, Debug)

///|
pub extend StumpError with Eq::{equal, not_equal}

///|
pub extend StumpError with @debug.Debug::{to_repr}

///|
/// Explicit completion or early-termination reason for mining and streaming operations.
pub(all) enum StopReason {
  Completed
  TargetKReached
  ExhaustedCandidates
} derive(Eq, Debug)

///|
pub extend StopReason with Eq::{equal, not_equal}

///|
pub extend StopReason with @debug.Debug::{to_repr}

///|
/// Checked numerical and resource-budget configuration for Matrix Profile computations.
pub struct StumpConfig {
  priv exclusion_zone : Int?
  priv sigma_threshold : Double
  priv max_series_length : Int
  priv max_pair_evaluations : Int64
  priv max_history_windows : Int
} derive(Eq, Debug)

///|
pub extend StumpConfig with Eq::{equal, not_equal}

///|
pub extend StumpConfig with @debug.Debug::{to_repr}

///|
pub fn StumpConfig::default() -> StumpConfig {
  {
    exclusion_zone: None,
    sigma_threshold: 1.0e-7,
    max_series_length: 100_000,
    max_pair_evaluations: 200_000_000L,
    max_history_windows: 100_000,
  }
}

///|
pub fn StumpConfig::new(
  exclusion_zone? : Int? = None,
  sigma_threshold? : Double = 1.0e-7,
  max_series_length? : Int = 100_000,
  max_pair_evaluations? : Int64 = 200_000_000L,
  max_history_windows? : Int = 100_000,
) -> StumpConfig raise StumpError {
  match exclusion_zone {
    Some(ez) =>
      if ez < 0 {
        raise InvalidArgument("exclusion_zone must be non-negative")
      }
    None => ()
  }
  if sigma_threshold.is_nan() ||
    sigma_threshold.is_inf() ||
    sigma_threshold <= 0.0 {
    raise InvalidArgument("sigma_threshold must be finite and positive")
  }
  if max_series_length < 3 {
    raise InvalidArgument("max_series_length must be at least 3")
  }
  if max_pair_evaluations <= 0L {
    raise InvalidArgument("max_pair_evaluations must be positive")
  }
  if max_history_windows < 1 {
    raise InvalidArgument("max_history_windows must be at least 1")
  }
  {
    exclusion_zone,
    sigma_threshold,
    max_series_length,
    max_pair_evaluations,
    max_history_windows,
  }
}

///|
pub fn StumpConfig::exclusion_zone_override(self : StumpConfig) -> Int? {
  self.exclusion_zone
}

///|
pub fn StumpConfig::sigma_threshold_value(self : StumpConfig) -> Double {
  self.sigma_threshold
}

///|
pub fn StumpConfig::series_length_limit(self : StumpConfig) -> Int {
  self.max_series_length
}

///|
pub fn StumpConfig::pair_evaluation_limit(self : StumpConfig) -> Int64 {
  self.max_pair_evaluations
}

///|
pub fn StumpConfig::history_window_limit(self : StumpConfig) -> Int {
  self.max_history_windows
}

///|
/// Resolve the self-join trivial-match exclusion radius (defaults to ceil(m / 4)).
pub fn StumpConfig::resolve_exclusion_zone(
  self : StumpConfig,
  window_size : Int,
) -> Int raise StumpError {
  if window_size < 3 {
    raise InvalidWindow("window_size m must be at least 3")
  }
  match self.exclusion_zone {
    Some(ez) => ez
    None => (window_size + 3) / 4
  }
}

///|
/// Validate series length and window size against configured budgets before allocation.
pub fn StumpConfig::check_series_budget(
  self : StumpConfig,
  series_length : Int,
  window_size : Int,
) -> Int raise StumpError {
  if window_size < 3 {
    raise InvalidWindow("window_size m must be at least 3")
  }
  if series_length > self.max_series_length {
    raise BudgetExceeded(
      "series length \{series_length} exceeds max_series_length \{self.max_series_length}",
    )
  }
  if window_size > series_length {
    raise InvalidWindow(
      "window_size \{window_size} exceeds series length \{series_length}",
    )
  }
  series_length - window_size + 1
}
