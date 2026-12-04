///|
test "distance_profile analytic exactness for affine, anti-correlated, orthogonal, and flat windows" {
  // Query: [1, -1, 1, -1] (mean 0, sigma 1, m = 4)
  let q = [1.0, -1.0, 1.0, -1.0]
  // Series windows of length 4:
  // idx 0: [10, 6, 10, 6] -> positively affine to q => corr = +1 => dist = 0
  // idx 4: [-5, 5, -5, 5] -> negatively affine to q => corr = -1 => dist = sqrt(4*m) = 4.0
  // idx 8: [1, 1, -1, -1] -> orthogonal to q        => corr = 0  => dist = sqrt(2*m) = sqrt(8)
  // idx 12: [7, 7, 7, 7]  -> flat                   => dist = sqrt(m) = 2.0
  let ts = [
    10.0, 6.0, 10.0, 6.0, -5.0, 5.0, -5.0, 5.0, 1.0, 1.0, -1.0, -1.0, 7.0, 7.0, 7.0,
    7.0,
  ]
  let dp = @moonstump.distance_profile(q, ts)
  let d = dp.distances()
  assert_eq(dp.nearest_index(), 0)
  assert_true(d[0] <= 1.0e-12)
  assert_true((d[4] - 4.0).abs() <= 1.0e-12)
  assert_true((d[8] - (8.0 : Double).sqrt()).abs() <= 1.0e-12)
  assert_true((d[12] - 2.0).abs() <= 1.0e-12)

  // Flat query against flat window -> 0.0, against non-flat -> sqrt(m) = 2.0
  let dp_flat = @moonstump.distance_profile([3.0, 3.0, 3.0, 3.0], ts)
  let df = dp_flat.distances()
  assert_true((df[0] - 2.0).abs() <= 1.0e-12)
  assert_eq(df[12], 0.0)
  assert_eq(dp_flat.nearest_index(), 12)
}

///|
test "distance_profile isolates NaN target windows and rejects non-finite query" {
  let nan = 0.0 / 0.0
  let dp = @moonstump.distance_profile([1.0, 2.0, 3.0], [
    nan, 1.0, 2.0, 5.0, 7.0, 9.0,
  ])
  let d = dp.distances()
  assert_true(d[0].is_inf())
  assert_true(d[1] > 0.1)
  assert_true(d[3] <= 1.0e-12)
  assert_eq(dp.nearest_index(), 3)
  assert_eq(dp.valid_candidates(), 3)

  try @moonstump.distance_profile([1.0, nan, 3.0], [1.0, 2.0, 3.0, 4.0]) catch {
    e => assert_true(e is @moonstump.InvalidArgument(_))
  } noraise {
    _ => fail("NaN query accepted")
  }
}
