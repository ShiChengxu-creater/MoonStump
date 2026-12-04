///|
test "default config and ceiling exclusion zone semantics" {
  let cfg = @moonstump.StumpConfig::default()
  assert_eq(cfg.series_length_limit(), 100_000)
  assert_eq(cfg.pair_evaluation_limit(), 200_000_000L)
  assert_eq(cfg.history_window_limit(), 100_000)
  assert_eq(cfg.resolve_exclusion_zone(3), 1)
  assert_eq(cfg.resolve_exclusion_zone(4), 1)
  assert_eq(cfg.resolve_exclusion_zone(5), 2)
  assert_eq(cfg.resolve_exclusion_zone(48), 12)
  assert_eq(cfg.resolve_exclusion_zone(52), 13)
}

///|
test "custom config validates invalid thresholds and budgets" {
  let custom = @moonstump.StumpConfig::new(
    exclusion_zone=Some(0),
    sigma_threshold=1.0e-8,
    max_series_length=512,
    max_pair_evaluations=10_000L,
    max_history_windows=64,
  )
  assert_eq(custom.resolve_exclusion_zone(12), 0)
  assert_eq(custom.exclusion_zone_override(), Some(0))
  assert_eq(custom.sigma_threshold_value(), 1.0e-8)

  try @moonstump.StumpConfig::new(exclusion_zone=Some(-1)) catch {
    e => assert_true(e is @moonstump.InvalidArgument(_))
  } noraise {
    _ => fail("negative exclusion zone accepted")
  }

  try @moonstump.StumpConfig::new(sigma_threshold=0.0 / 0.0) catch {
    e => assert_true(e is @moonstump.InvalidArgument(_))
  } noraise {
    _ => fail("NaN sigma_threshold accepted")
  }

  try @moonstump.StumpConfig::new(max_pair_evaluations=0L) catch {
    e => assert_true(e is @moonstump.InvalidArgument(_))
  } noraise {
    _ => fail("non-positive pair budget accepted")
  }

  try custom.resolve_exclusion_zone(2) catch {
    e => assert_true(e is @moonstump.InvalidWindow(_))
  } noraise {
    _ => fail("m < 3 accepted")
  }

  assert_eq(custom.check_series_budget(512, 12), 501)
  try custom.check_series_budget(513, 12) catch {
    e => assert_true(e is @moonstump.BudgetExceeded(_))
  } noraise {
    _ => fail("over-budget series accepted")
  }
}
