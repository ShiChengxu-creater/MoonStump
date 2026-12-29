///|
/// Structured error contract for all MoonStump entry points.
#derive(Eq, Debug)
pub(all) suberror StumpError {
  InvalidWindow(String)
  InvalidArgument(String)
  BudgetExceeded(String)
}

///|
pub extend StumpError with Eq::{equal, not_equal}

///|
pub extend StumpError with @debug.Debug::{to_repr}

///|
/// Explicit completion or early-termination reason for mining and streaming operations.
#derive(Eq, Debug)
pub(all) enum StopReason {
  Completed
  TargetKReached
  ExhaustedCandidates
}

///|
pub extend StopReason with Eq::{equal, not_equal}

///|
pub extend StopReason with @debug.Debug::{to_repr}

///|
/// Checked numerical and resource-budget configuration for Matrix Profile computations.
#derive(Eq, Debug)
struct StumpConfig {
  exclusion_zone : Int32?
  sigma_threshold : Double
  max_series_length : Int32
  max_pair_evaluations : Int64
  max_history_windows : Int32
}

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
  exclusion_zone~ : Int32? = None,
  sigma_threshold~ : Double = 1.0e-7,
  max_series_length~ : Int32 = 100_000,
  max_pair_evaluations~ : Int64 = 200_000_000L,
  max_history_windows~ : Int32 = 100_000,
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
pub fn StumpConfig::exclusion_zone_override(self : StumpConfig) -> Int32? {
  self.exclusion_zone
}

///|
pub fn StumpConfig::sigma_threshold_value(self : StumpConfig) -> Double {
  self.sigma_threshold
}

///|
pub fn StumpConfig::series_length_limit(self : StumpConfig) -> Int32 {
  self.max_series_length
}

///|
pub fn StumpConfig::pair_evaluation_limit(self : StumpConfig) -> Int64 {
  self.max_pair_evaluations
}

///|
pub fn StumpConfig::history_window_limit(self : StumpConfig) -> Int32 {
  self.max_history_windows
}

///|
/// Resolve the self-join trivial-match exclusion radius (defaults to ceil(m / 4)).
pub fn StumpConfig::resolve_exclusion_zone(
  self : StumpConfig,
  window_size : Int32,
) -> Int32 raise StumpError {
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
  series_length : Int32,
  window_size : Int32,
) -> Int32 raise StumpError {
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
