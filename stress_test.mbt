///|
struct SeededRng {
  mut state : UInt64
}

///|
fn SeededRng::new(seed : UInt64) -> SeededRng {
  { state: seed, }
}

///|
fn SeededRng::next_u64(self : SeededRng) -> UInt64 {
  self.state = self.state * 6364136223846793005UL + 1442695040888963407UL
  self.state
}

///|
fn SeededRng::next_unit(self : SeededRng) -> Double {
  let bits = (self.next_u64() >> 11).reinterpret_as_int64()
  bits.to_double() / 9007199254740992.0
}

///|
fn make_pathology_series(
  seed : UInt64,
  len : Int32,
  dc_offset : Double,
) -> Array[Double] {
  let rng = SeededRng::new(seed)
  let nan = 0.0 / 0.0
  let out : Array[Double] = []
  let mut i = 0
  while i < len {
    let r = rng.next_unit()
    if i == len / 3 {
      // Inject a 2-point NaN burst
      out.push(nan)
      i += 1
      if i < len {
        out.push(nan)
        i += 1
      }
    } else if i == len / 2 {
      // Inject an isolated 1e11 spike immediately followed by a 6-point flat plateau
      out.push(1.0e11)
      i += 1
      let plateau = dc_offset + 4.25
      let mut k = 0
      while k < 6 && i < len {
        out.push(plateau)
        k += 1
        i += 1
      }
    } else if i == len * 3 / 4 && i + 5 <= len {
      // Copy an exact affine rescaled subsequence from indices 2..6
      for k in 0..<5 {
        let base = out[2 + k]
        out.push(
          if base.is_nan() {
            dc_offset + 1.0
          } else {
            dc_offset + 2.5 * (base - dc_offset) - 3.0
          },
        )
      }
      i += 5
    } else {
      out.push(dc_offset + (r * 10.0 - 5.0))
      i += 1
    }
  }
  out
}

///|
fn audit_self_join_against_mass(
  ts : Array[Double],
  m : Int32,
  cfg : @moonstump.StumpConfig,
) -> Unit raise {
  let mp = @moonstump.stump(ts, m, config=cfg)
  let ez = mp.exclusion_zone()
  let l = mp.length()
  let p = mp.profile()
  let idx = mp.index()
  let lp = mp.left_profile()
  let li = mp.left_index()
  let rp = mp.right_profile()
  let ri = mp.right_index()
  let stats = @moonstump.SeriesStats::prepare(ts, m, config=cfg)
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
    let dp = @moonstump.distance_profile(q, ts, config=cfg).distances()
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
      if dp[j] < bf_d || (dp[j] == bf_d && (bf_i < 0 || j < bf_i)) {
        bf_d = dp[j]
        bf_i = j
      }
      if j < i &&
        (dp[j] < bf_ld || (dp[j] == bf_ld && (bf_li < 0 || j < bf_li))) {
        bf_ld = dp[j]
        bf_li = j
      }
      if j > i &&
        (dp[j] < bf_rd || (dp[j] == bf_rd && (bf_ri < 0 || j < bf_ri))) {
        bf_rd = dp[j]
        bf_ri = j
      }
    }
    if bf_i < 0 {
      assert_true(p[i].is_inf())
      assert_eq(idx[i], -1)
    } else {
      assert_true((i - idx[i]).abs() > ez)
      if (p[i] - bf_d).abs() > 1.0e-7 {
        fail("m=\{m} i=\{i} p=\{p[i]} bf=\{bf_d} idx=\{idx[i]} bf_i=\{bf_i}")
      }
      // Verify global profile matches min(left, right)
      let min_lr = if lp[i] <= rp[i] { lp[i] } else { rp[i] }
      assert_true((p[i] - min_lr).abs() <= 1.0e-12)
    }
    if bf_li < 0 {
      assert_true(lp[i].is_inf())
      assert_eq(li[i], -1)
    } else {
      assert_true(li[i] < i - ez)
      assert_true((lp[i] - bf_ld).abs() <= 1.0e-7)
    }
    if bf_ri < 0 {
      assert_true(rp[i].is_inf())
      assert_eq(ri[i], -1)
    } else {
      assert_true(ri[i] > i + ez)
      assert_true((rp[i] - bf_rd).abs() <= 1.0e-7)
    }
  }
}

///|
test "seeded mixed-pathology self-join matches direct MASS across 4 seeds and DC offsets" {
  let cases : Array[(UInt64, Int32, Int32, Double)] = [
    (101UL, 52, 4, 0.0),
    (202UL, 64, 5, 1.0e8),
    (303UL, 58, 7, -5.0e7),
    (404UL, 72, 11, 1.0e6),
  ]
  let cfg = @moonstump.StumpConfig::default()
  for c in cases {
    let (seed, len, m, offset) = c
    let ts = make_pathology_series(seed, len, offset)
    audit_self_join_against_mass(ts, m, cfg)
  }
}

///|
test "long-horizon 120-step Stumpi streaming matches batch stump across NaN, Inf, and flat plateaus" {
  let rng = SeededRng::new(9001UL)
  let nan = 0.0 / 0.0
  let pos_inf = 1.0 / 0.0
  let neg_inf = -1.0 / 0.0
  let full : Array[Double] = []
  for i in 0..<150 {
    if i == 42 || i == 43 || i == 95 {
      full.push(nan)
    } else if i == 68 {
      full.push(pos_inf)
    } else if i == 112 {
      full.push(neg_inf)
    } else if i >= 52 && i < 60 {
      full.push(7.5)
    } else if i >= 120 && i < 126 {
      full.push(full[i - 100])
    } else {
      full.push(rng.next_unit() * 20.0 - 10.0)
    }
  }
  let m = 5
  let warmup_len = 30
  let init : Array[Double] = []
  for i in 0..<warmup_len {
    init.push(full[i])
  }
  let grow = @moonstump.Stumpi::new(init, m, egress=false)
  let slide = @moonstump.Stumpi::new(init, m, egress=true)
  let mut total_repairs = 0

  for t in warmup_len..<full.length() {
    let prev_lp = grow.snapshot().left_profile()
    let rep_g = grow.update(full[t])
    let cur_lp = grow.snapshot().left_profile()
    for h in 0..<prev_lp.length() {
      if prev_lp[h].is_inf() {
        assert_true(cur_lp[h].is_inf())
      } else {
        assert_eq(cur_lp[h], prev_lp[h])
      }
    }
    let rep_s = slide.update(full[t])
    total_repairs += rep_s.evicted_repairs()
    assert_eq(rep_g.profile_length(), t + 1 - m + 1)
    assert_eq(rep_s.profile_length(), warmup_len - m + 1)

    // Verify no out-of-bounds or dangling indices on sliding window at every step
    let s_snap = slide.snapshot()
    let s_idx = s_snap.index()
    let s_li = s_snap.left_index()
    let s_ri = s_snap.right_index()
    let sl = s_snap.length()
    for u in 0..<sl {
      assert_true(s_idx[u] == -1 || (s_idx[u] >= 0 && s_idx[u] < sl))
      assert_true(s_li[u] == -1 || (s_li[u] >= 0 && s_li[u] < u))
      assert_true(s_ri[u] == -1 || (s_ri[u] > u && s_ri[u] < sl))
    }

    // Periodic exact comparison against fresh batch stump
    if (t - warmup_len) % 15 == 0 || t == full.length() - 1 {
      let prefix : Array[Double] = []
      for k in 0..<=t {
        prefix.push(full[k])
      }
      let want_g = @moonstump.stump(prefix, m)
      let gp = grow.snapshot().profile()
      let wp = want_g.profile()
      for k in 0..<wp.length() {
        if wp[k].is_inf() {
          assert_true(gp[k].is_inf())
        } else {
          assert_true((gp[k] - wp[k]).abs() <= 1.0e-7)
        }
      }

      let win : Array[Double] = []
      for k in (t + 1 - warmup_len)..<=t {
        win.push(full[k])
      }
      let want_s = @moonstump.stump(win, m)
      let sp = s_snap.profile()
      let wsp = want_s.profile()
      for k in 0..<wsp.length() {
        if wsp[k].is_inf() {
          assert_true(sp[k].is_inf())
        } else {
          assert_true((sp[k] - wsp[k]).abs() <= 1.0e-7)
        }
      }
    }
  }
  assert_true(total_repairs > 0)
  assert_eq(grow.step_count(), 120)
  assert_eq(slide.step_count(), 120)
}

///|
test "asymmetric AB-Join handles single-window, all-NaN, all-flat, and budget limits" {
  let nan = 0.0 / 0.0
  // Single window A vs longer B
  let single = @moonstump.stump_ab(
    [1.0, 2.0, 4.0, 1.0],
    [0.0, 3.0, 6.0, 12.0, 3.0, 9.0, 2.0],
    4,
  )
  assert_eq(single.length_a(), 1)
  assert_eq(single.length_b(), 4)
  assert_eq(single.index_ab()[0], 1)
  assert_true(single.profile_ab()[0] <= 1.0e-7)

  // All-NaN B yields all +Infinity and index -1
  let all_nan = @moonstump.stump_ab(
    [1.0, 2.0, 3.0, 4.0, 5.0],
    [nan, nan, nan, nan],
    4,
  )
  assert_eq(all_nan.valid_windows_b(), 0)
  assert_true(all_nan.profile_ab()[0].is_inf())
  assert_eq(all_nan.index_ab()[0], -1)

  // All-flat A vs mixed B -> 0.0 against flat window, sqrt(m) against non-flat
  let flat_a = [2.0, 2.0, 2.0, 2.0, 2.0]
  let mixed_b = [1.0, 3.0, 2.0, 5.0, 8.0, 8.0, 8.0, 8.0]
  let ab_flat = @moonstump.stump_ab(flat_a, mixed_b, 4)
  assert_eq(ab_flat.profile_ab()[0], 0.0)
  assert_eq(ab_flat.index_ab()[0], 4)
  assert_true((ab_flat.profile_ba()[0] - 2.0).abs() <= 1.0e-12)
  assert_eq(ab_flat.profile_ba()[4], 0.0)

  // Pair evaluation budget exceeded
  let tight = @moonstump.StumpConfig::new(max_pair_evaluations=3L)
  try @moonstump.stump_ab(flat_a, mixed_b, 4, config=tight) catch {
    e => assert_true(e is @moonstump.BudgetExceeded(_))
  } noraise {
    _ => fail("over-budget AB-join accepted")
  }
}

///|
test "degenerate boundaries: all-constant, ez=0, ez>=l, and tiny 1e-5 scale" {
  // All-constant series
  let const_ts = [42.0, 42.0, 42.0, 42.0, 42.0, 42.0, 42.0, 42.0]
  let mp_c = @moonstump.stump(const_ts, 4)
  assert_eq(mp_c.flat_windows(), 5)
  assert_eq(mp_c.profile()[0], 0.0)
  assert_eq(mp_c.index()[0], 2)
  assert_eq(mp_c.profile()[2], 0.0)
  assert_eq(mp_c.index()[2], 0)

  // Exclusion zone covering entire profile -> no valid pairs, mining exhausts cleanly
  let huge_ez = @moonstump.StumpConfig::new(exclusion_zone=Some(10))
  let mp_empty = @moonstump.stump(const_ts, 4, config=huge_ez)
  assert_eq(mp_empty.evaluated_pairs(), 0L)
  assert_true(mp_empty.profile()[0].is_inf())
  let mrep = @moonstump.top_motifs(mp_empty, const_ts, 1, config=huge_ez)
  assert_eq(mrep.motifs().length(), 0)
  assert_eq(mrep.stop_reason(), @moonstump.ExhaustedCandidates)
  let drep = @moonstump.top_discords(mp_empty, 1)
  assert_eq(drep.discords().length(), 0)
  assert_eq(drep.skipped_invalid(), 5)
  assert_eq(drep.stop_reason(), @moonstump.ExhaustedCandidates)

  // Tiny 1e-5 amplitude with configured sigma_threshold = 1e-9
  let tiny_cfg = @moonstump.StumpConfig::new(sigma_threshold=1.0e-9)
  let tiny = [1.0e-5, 2.0e-5, 0.0, 3.0e-5, 5.0e-5, 1.0e-5, 2.0e-5, 0.0, 3.0e-5]
  let mp_tiny = @moonstump.stump(tiny, 4, config=tiny_cfg)
  assert_eq(mp_tiny.flat_windows(), 0)
  assert_true(mp_tiny.profile()[0] <= 1.0e-7)
  assert_eq(mp_tiny.index()[0], 5)
}

///|
test "FLUSS 3-regime segmentation, all-invalid indices, and input validation" {
  // 3 distinct periodic regimes: [1,1,-1,-1] x 10, [0,1,3,7] x 10, [1,-2,3,-1] x 10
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
  for _ in 0..<10 {
    ts.push(1.0)
    ts.push(-2.0)
    ts.push(3.0)
    ts.push(-1.0)
  }
  let mp = @moonstump.stump(ts, 4)
  let seg = mp.fluss(3, excl_factor=2)
  assert_eq(seg.stop_reason(), @moonstump.TargetKReached)
  let locs = seg.regime_locations()
  assert_eq(locs.length(), 2)
  assert_true((locs[0] - locs[1]).abs() >= seg.exclusion_zone())
  let lo = if locs[0] < locs[1] { locs[0] } else { locs[1] }
  let hi = if locs[0] < locs[1] { locs[1] } else { locs[0] }
  assert_true(lo >= 34 && lo <= 42)
  assert_true(hi >= 74 && hi <= 82)

  // All invalid indices (-1) produces zero arc counts and all-1.0 CAC
  let all_inv = @moonstump.fluss(
    [-1, -1, -1, -1, -1, -1, -1, -1],
    2,
    2,
    excl_factor=1,
  )
  for k in 0..<8 {
    assert_eq(all_inv.arc_counts()[k], 0)
    assert_eq(all_inv.cac()[k], 1.0)
  }

  // Invalid FLUSS arguments rejected
  try @moonstump.fluss([1, 0], 2, 2, excl_factor=1) catch {
    e => assert_true(e is @moonstump.InvalidWindow(_))
  } noraise {
    _ => fail("short mp_index accepted")
  }
  try @moonstump.fluss([1, 0, 1, 0], 2, 1, excl_factor=1) catch {
    e => assert_true(e is @moonstump.InvalidArgument(_))
  } noraise {
    _ => fail("num_regimes < 2 accepted")
  }
  try
    @moonstump.fluss(
      [1, 0, 1, 0],
      2,
      2,
      excl_factor=1,
      custom_iac=Some([-1.0, 1.0, 1.0, 1.0]),
    )
  catch {
    e => assert_true(e is @moonstump.InvalidArgument(_))
  } noraise {
    _ => fail("negative custom_iac accepted")
  }
}

///|
test "returned arrays are detached copies and never alias internal state" {
  let ts = [
    0.0, 1.0, 2.0, 0.0, 0.0, 1.0, 2.0, 0.0, 0.0, 3.0, -3.0, 4.0, 0.0, 1.0, 2.0, 0.0,
    0.0, 1.0, 2.0, 0.0,
  ]
  let stats = @moonstump.SeriesStats::prepare(ts, 4)
  let vals = stats.values()
  vals[0] = -999.0
  assert_eq(stats.values()[0], 0.0)

  let dp = @moonstump.distance_profile([0.0, 1.0, 2.0, 0.0], ts)
  let d_arr = dp.distances()
  d_arr[0] = 999.0
  assert_true(dp.distances()[0] <= 1.0e-7)

  let mp = @moonstump.stump(ts, 4)
  let p = mp.profile()
  let idx = mp.index()
  let lp = mp.left_profile()
  let li = mp.left_index()
  let rp = mp.right_profile()
  let ri = mp.right_index()
  p[0] = 999.0
  idx[0] = -999
  lp[4] = 999.0
  li[4] = -999
  rp[0] = 999.0
  ri[0] = -999
  assert_true(mp.profile()[0] <= 1.0e-7)
  assert_eq(mp.index()[0], 4)
  assert_true(mp.left_profile()[4] <= 1.0e-7)
  assert_eq(mp.left_index()[4], 0)
  assert_true(mp.right_profile()[0] <= 1.0e-7)
  assert_eq(mp.right_index()[0], 4)

  let motifs = @moonstump.top_motifs(mp, ts, 1)
  let g0 = motifs.motifs()[0]
  let occ = g0.occurrences()
  occ[0] = -999
  assert_eq(g0.occurrences()[0], 0)

  let stream = @moonstump.Stumpi::new(ts, 4, egress=true)
  let buf = stream.buffer()
  buf[0] = -999.0
  assert_eq(stream.buffer()[0], 0.0)

  let seg = mp.fluss(2, excl_factor=1)
  let cac = seg.cac()
  let locs = seg.regime_locations()
  cac[0] = -999.0
  locs[0] = -999
  assert_eq(seg.cac()[0], 1.0)
  assert_true(seg.regime_locations()[0] >= 0)
}

///|
test "extreme 1e200 magnitude scale immunity across stats, MASS, stump, stump_ab, and Stumpi" {
  let base : Array[Double] = [
    1.0, -2.0, 3.5, 0.5, -1.5, 4.0, 1.0, -2.0, 3.5, 0.5, -3.0, 2.5, 0.25, -4.5, 1.5,
    -0.5, 1.0, -2.0, 3.5, 0.5, 2.0, -1.0, 0.75, -2.25,
  ]
  let huge : Array[Double] = []
  let shifted : Array[Double] = []
  for v in base {
    huge.push(v * 1.0e200)
    shifted.push(1.0e8 + v)
  }
  let m = 4

  // SeriesStats & MASS
  let stats_h = @moonstump.SeriesStats::prepare(huge, m)
  assert_eq(stats_h.valid_window_count(), base.length() - m + 1)
  assert_eq(stats_h.flat_window_count(), 0)
  let q_b = [base[0], base[1], base[2], base[3]]
  let q_h = [huge[0], huge[1], huge[2], huge[3]]
  let dp_b = @moonstump.distance_profile(q_b, base)
  let dp_h = @moonstump.distance_profile(q_h, huge)
  assert_true(dp_h.nearest_distance() <= 1.0e-7)
  for k in 0..<dp_b.length() {
    let d_h = dp_h.distances()[k]
    assert_true(!d_h.is_nan() && !d_h.is_inf())
    assert_true((d_h - dp_b.distances()[k]).abs() <= 1.0e-7)
  }
  // Unique-match query verifies exact nearest_index parity under 1e200 scaling
  let uq_b = [base[2], base[3], base[4], base[5]]
  let uq_h = [huge[2], huge[3], huge[4], huge[5]]
  assert_eq(
    @moonstump.distance_profile(uq_h, huge).nearest_index(),
    @moonstump.distance_profile(uq_b, base).nearest_index(),
  )

  // Self-join stump
  let mp_b = @moonstump.stump(base, m)
  let mp_h = @moonstump.stump(huge, m)
  for k in 0..<mp_b.length() {
    let d_h = mp_h.profile()[k]
    assert_true(!d_h.is_nan() && !d_h.is_inf())
    assert_true((d_h - mp_b.profile()[k]).abs() <= 1.0e-7)
  }

  // Cross-series AB-join: huge vs huge AND huge vs 1e8 DC-offset normal scale
  let ab_b = @moonstump.stump_ab(base, base, m)
  let ab_hh = @moonstump.stump_ab(huge, huge, m)
  let ab_hs = @moonstump.stump_ab(huge, shifted, m)
  for k in 0..<ab_b.length_a() {
    assert_true(!ab_hh.profile_ab()[k].is_nan())
    assert_true(!ab_hs.profile_ab()[k].is_nan())
    assert_true((ab_hh.profile_ab()[k] - ab_b.profile_ab()[k]).abs() <= 1.0e-7)
    assert_true((ab_hs.profile_ab()[k] - ab_b.profile_ab()[k]).abs() <= 1.0e-7)
  }

  // Streaming Stumpi (growing and sliding egress) on 1e200 values
  let init_h : Array[Double] = []
  for i in 0..<12 {
    init_h.push(huge[i])
  }
  let grow_h = @moonstump.Stumpi::new(init_h, m, egress=false)
  let slide_h = @moonstump.Stumpi::new(init_h, m, egress=true)
  for i in 12..<huge.length() {
    let rg = grow_h.update(huge[i])
    let rs = slide_h.update(huge[i])
    assert_true(!rg.latest_distance().is_nan())
    assert_true(!rs.latest_distance().is_nan())
  }
  let snap_g = grow_h.snapshot()
  for k in 0..<mp_h.length() {
    assert_true((snap_g.profile()[k] - mp_h.profile()[k]).abs() <= 1.0e-7)
  }
}

///|
test "long-horizon 600-step Stumpi periodic re-anchor and evaluated_pairs accounting" {
  let rng = SeededRng::new(20261226UL)
  let warmup = 48
  let steps = 600
  let m = 8
  let full : Array[Double] = []
  for i in 0..<(warmup + steps) {
    let p1 = (i % 17 - 8).to_double() * 0.25
    let p2 = (i % 29 - 14).to_double() * 0.1
    let base = p1 * p1 - 0.5 * p2 + (rng.next_unit() - 0.5) * 0.8
    full.push(base)
  }
  let init : Array[Double] = []
  for i in 0..<warmup {
    init.push(full[i])
  }
  let slide = @moonstump.Stumpi::new(init, m, egress=true)
  let grow = @moonstump.Stumpi::new(init, m, egress=false)
  let mut prev_eval_s = slide.snapshot().evaluated_pairs()
  let mut prev_eval_g = grow.snapshot().evaluated_pairs()
  assert_true(prev_eval_s > 0L)
  assert_true(prev_eval_g > 0L)

  for step in 0..<steps {
    let v = full[warmup + step]
    ignore(slide.update(v))
    let cur_eval_s = slide.snapshot().evaluated_pairs()
    assert_true(cur_eval_s > prev_eval_s)
    prev_eval_s = cur_eval_s

    if step < 280 {
      ignore(grow.update(v))
      let cur_eval_g = grow.snapshot().evaluated_pairs()
      assert_true(cur_eval_g > prev_eval_g)
      prev_eval_g = cur_eval_g
    }

    // Audit across 256-step and 512-step periodic re-anchor boundaries and final step
    let s1 = step + 1
    if s1 == 255 || s1 == 256 || s1 == 257 || s1 == 512 || s1 == steps {
      let win : Array[Double] = []
      let start = s1
      for k in start..<(start + warmup) {
        win.push(full[k])
      }
      let want = @moonstump.stump(win, m)
      let got = slide.snapshot()
      for k in 0..<want.length() {
        assert_true((got.profile()[k] - want.profile()[k]).abs() <= 1.0e-7)
      }
    }
  }
  assert_eq(slide.step_count(), 600)
  // Verify growing stream also stayed accurate past step 256 re-anchor
  let prefix : Array[Double] = []
  for k in 0..<(warmup + 280) {
    prefix.push(full[k])
  }
  let want_g = @moonstump.stump(prefix, m)
  let got_g = grow.snapshot()
  for k in 0..<want_g.length() {
    assert_true((got_g.profile()[k] - want_g.profile()[k]).abs() <= 1.0e-7)
  }
}

///|
test "top_motifs captures 3rd affine copy under 1e8 DC offset and validates mining args" {
  let dc = 1.0e8
  let pat = [0.0, 1.5, 4.0, 0.5, 2.5]
  let ts : Array[Double] = [
    dc + pat[0],
    dc + pat[1],
    dc + pat[2],
    dc + pat[3],
    dc + pat[4],
    dc - 3.0,
    dc + 5.0,
    dc - 2.0,
    dc + pat[0],
    dc + pat[1],
    dc + pat[2],
    dc + pat[3],
    dc + pat[4],
    dc + 4.5,
    dc - 4.0,
    dc + 1.0,
    dc + 3.7 * pat[0] - 12.3,
    dc + 3.7 * pat[1] - 12.3,
    dc + 3.7 * pat[2] - 12.3,
    dc + 3.7 * pat[3] - 12.3,
    dc + 3.7 * pat[4] - 12.3,
  ]
  let mp = @moonstump.stump(ts, 5)
  let rep = @moonstump.top_motifs(mp, ts, 1, max_matches=5)
  assert_eq(rep.motifs().length(), 1)
  assert_eq(rep.motifs()[0].occurrences().length(), 3)

  // Parameter validation on top_motifs and top_discords
  try @moonstump.top_motifs(mp, ts, 1, max_matches=1) catch {
    e => assert_true(e is @moonstump.InvalidArgument(_))
  } noraise {
    _ => fail("max_matches < 2 accepted")
  }
  try @moonstump.top_motifs(mp, ts, 1, max_distance=-0.5) catch {
    e => assert_true(e is @moonstump.InvalidArgument(_))
  } noraise {
    _ => fail("negative max_distance accepted")
  }
  try @moonstump.top_motifs(mp, ts, 1, radius_ratio=0.5) catch {
    e => assert_true(e is @moonstump.InvalidArgument(_))
  } noraise {
    _ => fail("radius_ratio < 1 accepted")
  }
  try @moonstump.top_motifs(mp, [1.0, 2.0, 3.0], 1) catch {
    e => assert_true(e is @moonstump.InvalidArgument(_))
  } noraise {
    _ => fail("mismatched series length accepted")
  }
  try @moonstump.top_discords(mp, 1, min_separation=Some(-1)) catch {
    e => assert_true(e is @moonstump.InvalidArgument(_))
  } noraise {
    _ => fail("negative min_separation accepted")
  }
}

///|
test "fluss rejects invalid negative mp_index values below -1" {
  try @moonstump.fluss([-2, 0, 1, 2], 2, 2, excl_factor=1) catch {
    e => assert_true(e is @moonstump.InvalidArgument(_))
  } noraise {
    _ => fail("mp_index < -1 accepted")
  }
  // Sentinel -1 remains valid and skipped
  let ok = @moonstump.fluss([-1, 2, 1, -1], 2, 2, excl_factor=1)
  assert_eq(ok.arc_counts()[1], 2)
}
