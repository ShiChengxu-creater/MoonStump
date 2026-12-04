///|
test "stump MPX matches brute-force MASS across NaN gaps, flat segments, and 1e9 offset" {
  let nan = 0.0 / 0.0
  let ts = [
    1.0, 3.0, 2.0, 5.0, 4.0, 4.0, 4.0, 4.0, nan, 2.0, 6.0, 4.0, 10.0, 8.0, 7.0, 9.0,
    6.0, 2.0,
  ]
  let m = 4
  let mp = @moonstump.stump(ts, m)
  let ez = mp.exclusion_zone()
  assert_eq(ez, 1)
  let l = mp.length()
  assert_eq(l, ts.length() - m + 1)

  let p = mp.profile()
  let idx = mp.index()
  let lp = mp.left_profile()
  let li = mp.left_index()
  let rp = mp.right_profile()
  let ri = mp.right_index()

  let stats = @moonstump.SeriesStats::prepare(ts, m)
  let inf = 1.0 / 0.0
  for i in 0..<l {
    if !stats.is_valid(i) {
      assert_true(p[i].is_inf())
      assert_eq(idx[i], -1)
      assert_true(lp[i].is_inf())
      assert_eq(li[i], -1)
      assert_true(rp[i].is_inf())
      assert_eq(ri[i], -1)
      continue
    }
    let q : Array[Double] = []
    for k in 0..<m {
      q.push(ts[i + k])
    }
    let dp = @moonstump.distance_profile(q, ts).distances()
    let mut bf_d = inf
    let mut bf_i = -1
    let mut bf_ld = inf
    let mut bf_li = -1
    let mut bf_rd = inf
    let mut bf_ri = -1
    for j in 0..<l {
      if (i - j).abs() <= ez || dp[j].is_inf() {
        continue
      }
      if dp[j] < bf_d {
        bf_d = dp[j]
        bf_i = j
      }
      if j < i && dp[j] < bf_ld {
        bf_ld = dp[j]
        bf_li = j
      }
      if j > i && dp[j] < bf_rd {
        bf_rd = dp[j]
        bf_ri = j
      }
    }
    assert_true((p[i] - bf_d).abs() <= 1.0e-7)
    assert_eq(idx[i], bf_i)
    if bf_li == -1 {
      assert_true(lp[i].is_inf())
      assert_eq(li[i], -1)
    } else {
      assert_true((lp[i] - bf_ld).abs() <= 1.0e-7)
      assert_eq(li[i], bf_li)
    }
    if bf_ri == -1 {
      assert_true(rp[i].is_inf())
      assert_eq(ri[i], -1)
    } else {
      assert_true((rp[i] - bf_rd).abs() <= 1.0e-7)
      assert_eq(ri[i], bf_ri)
    }
  }

  // Exact motif check: window 0 [1,3,2,5] and window 9 [2,6,4,10] are exact 2x scale!
  assert_true(p[0] <= 1.0e-7)
  assert_eq(idx[0], 9)
  assert_eq(li[9], 0)

  // Budget enforcement check
  let tight = @moonstump.StumpConfig::new(max_pair_evaluations=5L)
  try @moonstump.stump(ts, m, config=tight) catch {
    e => assert_true(e is @moonstump.BudgetExceeded(_))
  } noraise {
    _ => fail("over-budget self-join accepted")
  }
}
