///|
fn approx_eq(a : Double, b : Double, tol : Double) -> Bool {
  (a - b).abs() <= tol
}

///|
test "chunked Chan-Welford resists 1e9 DC offset and spike contamination" {
  let base = [1.0, -1.0, 2.0, -2.0, 3.0, -3.0, 1.5, -1.5, 0.5, -0.5]
  let shifted : Array[Double] = []
  for x in base {
    shifted.push(1.0e9 + x)
  }
  let s_base = @moonstump.SeriesStats::prepare(base, 4)
  let s_shift = @moonstump.SeriesStats::prepare(shifted, 4)
  assert_eq(s_base.profile_length(), 7)
  assert_eq(s_base.valid_window_count(), 7)
  assert_eq(s_base.flat_window_count(), 0)
  for i in 0..<7 {
    assert_true(approx_eq(s_base.sigma_at(i), s_shift.sigma_at(i), 1.0e-9))
    assert_true(
      approx_eq(s_shift.mean_at(i) - 1.0e9, s_base.mean_at(i), 1.0e-7),
    )
  }

  // Spike at index 0 must never turn subsequent constant plateau non-flat
  let spike_then_flat = [1.0e12, 5.0, 5.0, 5.0, 5.0, 5.0]
  let sp = @moonstump.SeriesStats::prepare(spike_then_flat, 3)
  assert_eq(sp.is_flat(0), false)
  assert_eq(sp.is_flat(1), true)
  assert_eq(sp.is_flat(2), true)
  assert_eq(sp.is_flat(3), true)
  assert_eq(sp.sigma_at(1), 0.0)
}

///|
test "non-finite values isolate only overlapping windows and preserve input copy" {
  let nan = 0.0 / 0.0
  let input = [1.0, 2.0, 3.0, nan, 4.0, 4.0, 4.0, 5.0]
  let stats = @moonstump.SeriesStats::prepare(input, 3)
  input[0] = 999.0
  assert_eq(stats.values()[0], 1.0)
  assert_eq(stats.profile_length(), 6)
  // Windows: [0..2] valid, [1..3] invalid, [2..4] invalid, [3..5] invalid, [4..6] flat, [5..7] valid
  assert_eq(stats.is_valid(0), true)
  assert_eq(stats.is_valid(1), false)
  assert_eq(stats.is_valid(2), false)
  assert_eq(stats.is_valid(3), false)
  assert_eq(stats.is_valid(4), true)
  assert_eq(stats.is_flat(4), true)
  assert_eq(stats.is_valid(5), true)
  assert_eq(stats.is_flat(5), false)
  assert_eq(stats.valid_window_count(), 3)
  assert_eq(stats.flat_window_count(), 1)
}
