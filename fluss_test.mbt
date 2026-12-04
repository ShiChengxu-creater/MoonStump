///|
test "fluss detects clean two-regime boundary with zero cross-regime arcs" {
  // Regime 1 (indices 0..39): period-4 square-like wave [1, 1, -1, -1]
  // Regime 2 (indices 40..79): period-4 ramp wave [0, 1, 3, 7]
  let ts : Array[Double] = []
  for _ in 0..<10 {
    ts.push(1.0)
    ts.push(1.0)
    ts.push(-1.0)
    ts.push(-1.0)
  }
  for _ in 0..<10 {
    ts.push(0.0)
    ts.push(1.0)
    ts.push(3.0)
    ts.push(7.0)
  }
  let m = 4
  let mp = @moonstump.stump(ts, m)
  let res = mp.fluss(2, excl_factor=2)
  assert_eq(res.stop_reason(), @moonstump.TargetKReached)
  let locs = res.regime_locations()
  assert_eq(locs.length(), 1)
  // Transition occurs around index 36..40 where windows cross from regime 1 into regime 2
  assert_true(locs[0] >= 35 && locs[0] <= 41)
  assert_true(res.cac()[locs[0]] < 0.15)
  // Boundary exclusion zones must be clamped to 1.0
  assert_eq(res.cac()[0], 1.0)
  assert_eq(res.cac()[mp.length() - 1], 1.0)
}

///|
test "fluss supports custom_iac and validates out-of-bounds index arrays" {
  let idx = [2, 3, 0, 1, 6, 7, 4, 5]
  let custom = [1.0, 2.0, 2.0, 2.0, 2.0, 2.0, 2.0, 1.0]
  let res = @moonstump.fluss(idx, 2, 2, excl_factor=1, custom_iac=Some(custom))
  // Arcs in 0..3 stay inside 0..3, arcs in 4..7 stay inside 4..7 => zero arcs cross cut 3!
  assert_eq(res.arc_counts()[3], 0)
  assert_eq(res.cac()[3], 0.0)
  assert_eq(res.regime_locations(), [3])

  try @moonstump.fluss([0, 99, 1, 2], 2, 2, excl_factor=1) catch {
    e => assert_true(e is @moonstump.InvalidArgument(_))
  } noraise {
    _ => fail("out-of-bounds mp_index accepted")
  }
}
