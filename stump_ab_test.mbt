///|
test "stump_ab asymmetric bidirectional join matches query distance_profile" {
  let nan = 0.0 / 0.0
  let a = [1.0, 4.0, 2.0, 8.0, nan, 5.0, 5.0, 5.0, 3.0]
  let b = [
    10.0, 10.0, 10.0, -2.0, 3.0, 9.0, 5.0, 17.0, 1.0, 2.0, nan, 6.0, 4.0, 8.0,
  ]
  let m = 4
  let ab = @moonstump.stump_ab(a, b, m)
  assert_eq(ab.length_a(), a.length() - m + 1)
  assert_eq(ab.length_b(), b.length() - m + 1)

  let pab = ab.profile_ab()
  let iab = ab.index_ab()
  let pba = ab.profile_ba()
  let iba = ab.index_ba()

  let sa = @moonstump.SeriesStats::prepare(a, m)
  for i in 0..<ab.length_a() {
    if !sa.is_valid(i) {
      assert_true(pab[i].is_inf())
      assert_eq(iab[i], -1)
    } else {
      let q : Array[Double] = []
      for k in 0..<m {
        q.push(a[i + k])
      }
      let dp = @moonstump.distance_profile(q, b)
      assert_true((pab[i] - dp.nearest_distance()).abs() <= 1.0e-7)
      assert_eq(iab[i], dp.nearest_index())
    }
  }

  let sb = @moonstump.SeriesStats::prepare(b, m)
  for j in 0..<ab.length_b() {
    if !sb.is_valid(j) {
      assert_true(pba[j].is_inf())
      assert_eq(iba[j], -1)
    } else {
      let q : Array[Double] = []
      for k in 0..<m {
        q.push(b[j + k])
      }
      let dp = @moonstump.distance_profile(q, a)
      assert_true((pba[j] - dp.nearest_distance()).abs() <= 1.0e-7)
      assert_eq(iba[j], dp.nearest_index())
    }
  }

  // Window a[0..3] = [1,4,2,8] and b[4..7] = [3,9,5,17] = 2*a + 1 => exact match!
  assert_true(pab[0] <= 1.0e-7)
  assert_eq(iab[0], 4)
}
