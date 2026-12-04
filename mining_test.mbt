///|
test "top_motifs and top_discords enforce exclusion zones, skip NaN, and report exhaustion" {
  let nan = 0.0 / 0.0
  // Periodic sawtooth [0, 1, 2, 0] (two clean pairs of periods so every phase has a 0-distance twin)
  // plus one sharp shape anomaly [0, 2, -3, 4] at indices 8..11 and a trailing NaN gap at index 20
  let ts = [
    0.0, 1.0, 2.0, 0.0, // 0..3 clean period 1
     0.0, 1.0, 2.0, 0.0, // 4..7 clean period 2
     0.0, 2.0, -3.0, 4.0, // 8..11 shape anomaly
     0.0, 1.0, 2.0, 0.0, // 12..15 clean period 3
     0.0, 1.0, 2.0, 0.0, // 16..19 clean period 4
     nan, 1.0, 2.0, 0.0,
  ]
  let m = 4
  let mp = @moonstump.stump(ts, m)
  let motif_rep = @moonstump.top_motifs(mp, ts, 1, max_matches=6)
  assert_eq(motif_rep.stop_reason(), @moonstump.TargetKReached)
  let m0 = motif_rep.motifs()[0]
  assert_eq(m0.primary_pair(), (0, 4))
  assert_true(m0.distance() <= 1.0e-7)
  assert_eq(m0.occurrences(), [0, 4, 12, 16])

  // Requesting k = 25 on short series must stop cleanly with ExhaustedCandidates
  let disc_rep = @moonstump.top_discords(mp, 25)
  assert_eq(disc_rep.stop_reason(), @moonstump.ExhaustedCandidates)
  // NaN at index 20 invalidates windows 17, 18, 19, 20 (4 windows out of 21)
  assert_eq(disc_rep.skipped_invalid(), 4)
  let discords = disc_rep.discords()
  assert_true(discords.length() >= 3)
  // Top discord strictly overlaps the injected anomaly at indices 8..11 (windows 5..11)
  let top = discords[0]
  assert_true(top.index() >= 5 && top.index() <= 11)
  assert_true(!top.distance().is_inf() && top.distance() > 1.5)
  for a in 0..<discords.length() {
    assert_true(discords[a].index() < 17)
    for b in (a + 1)..<discords.length() {
      assert_true(
        (discords[a].index() - discords[b].index()).abs() >
        disc_rep.exclusion_zone(),
      )
    }
  }
}
