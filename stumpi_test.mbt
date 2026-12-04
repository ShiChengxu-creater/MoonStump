///|
fn assert_profiles_match(
  got : @moonstump.MatrixProfile,
  want : @moonstump.MatrixProfile,
) -> Unit raise {
  assert_eq(got.length(), want.length())
  let gp = got.profile()
  let wp = want.profile()
  let gi = got.index()
  let wi = want.index()
  let glp = got.left_profile()
  let wlp = want.left_profile()
  let gli = got.left_index()
  let wli = want.left_index()
  let grp = got.right_profile()
  let wrp = want.right_profile()
  let gri = got.right_index()
  let wri = want.right_index()
  for k in 0..<got.length() {
    if wp[k].is_inf() {
      assert_true(gp[k].is_inf())
      assert_eq(gi[k], -1)
    } else {
      assert_true((gp[k] - wp[k]).abs() <= 1.0e-7)
      if (gp[k] - wp[k]).abs() <= 1.0e-12 {
        assert_eq(gi[k], wi[k])
      }
    }
    if wlp[k].is_inf() {
      assert_true(glp[k].is_inf())
      assert_eq(gli[k], -1)
    } else {
      assert_true((glp[k] - wlp[k]).abs() <= 1.0e-7)
      if (glp[k] - wlp[k]).abs() <= 1.0e-12 {
        assert_eq(gli[k], wli[k])
      }
    }
    if wrp[k].is_inf() {
      assert_true(grp[k].is_inf())
      assert_eq(gri[k], -1)
    } else {
      assert_true((grp[k] - wrp[k]).abs() <= 1.0e-7)
      if (grp[k] - wrp[k]).abs() <= 1.0e-12 {
        assert_eq(gri[k], wri[k])
      }
    }
  }
}

///|
test "Stumpi growing and sliding egress modes match batch stump step-by-step including NaN recovery" {
  let nan = 0.0 / 0.0
  let full = [
    1.0, 3.0, 2.0, 5.0, 0.0, -1.0, 2.0, 4.0, 1.0, 3.0, 2.0, 5.0, nan, 2.0, 2.0, 2.0,
    2.0, 4.0, 1.0, 6.0, 3.0, 9.0,
  ]
  let m = 4
  let warmup_len = 9
  let init : Array[Double] = []
  for i in 0..<warmup_len {
    init.push(full[i])
  }

  let grow = @moonstump.Stumpi::new(init, m, egress=false)
  let slide = @moonstump.Stumpi::new(init, m, egress=true)

  for t in warmup_len..<full.length() {
    let x = full[t]
    let prev_lp = grow.snapshot().left_profile()
    let rep_g = grow.update(x)
    assert_eq(rep_g.profile_length(), t + 1 - m + 1)
    // Causal left_profile of existing historical windows must never change on append!
    let cur_lp = grow.snapshot().left_profile()
    for h in 0..<prev_lp.length() {
      if prev_lp[h].is_inf() {
        assert_true(cur_lp[h].is_inf())
      } else {
        assert_eq(cur_lp[h], prev_lp[h])
      }
    }

    let prefix : Array[Double] = []
    for k in 0..<=t {
      prefix.push(full[k])
    }
    assert_profiles_match(grow.snapshot(), @moonstump.stump(prefix, m))

    let rep_s = slide.update(x)
    assert_eq(rep_s.profile_length(), warmup_len - m + 1)
    let win : Array[Double] = []
    for k in (t + 1 - warmup_len)..<=t {
      win.push(full[k])
    }
    assert_profiles_match(slide.snapshot(), @moonstump.stump(win, m))
  }
}

///|
test "Stumpi rejected budget update preserves internal snapshot unchanged" {
  let cfg = @moonstump.StumpConfig::new(max_history_windows=4)
  let st = @moonstump.Stumpi::new([1.0, 2.0, 4.0, 3.0, 5.0, 2.0], 3, config=cfg)
  let before = st.snapshot()
  let before_buf = st.buffer()
  try st.update(9.0) catch {
    e => assert_true(e is @moonstump.BudgetExceeded(_))
  } noraise {
    _ => fail("over-budget Stumpi append accepted")
  }
  assert_eq(st.snapshot(), before)
  assert_eq(st.buffer(), before_buf)
  assert_eq(st.step_count(), 0)
}
