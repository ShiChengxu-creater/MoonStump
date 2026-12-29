///|
fn parse_pos_int(s : String) -> Int32? {
  if s.is_empty() {
    return None
  }
  let mut acc = 0
  for c in s.iter() {
    let d = c.to_int() - 48
    if d < 0 || d > 9 {
      return None
    }
    acc = acc * 10 + d
  }
  if acc > 0 {
    Some(acc)
  } else {
    None
  }
}

///|
/// Pure algebraic + LCG signal generator (zero libm transcendental variance across native/js/wasm-gc).
fn make_series(n : Int32) -> Array[Double] {
  let out = Array::make(n, 0.0)
  let mut state : UInt64 = 0x9E3779B97F4A7C15UL
  for i in 0..<n {
    state = state * 6364136223846793005UL + 1442695040888963407UL
    let u = (state >> 11).reinterpret_as_int64().to_double() /
      9007199254740992.0
    let p1 = (i % 31 - 15).to_double() * 0.125
    let p2 = (i % 53 - 26).to_double() * 0.0625
    // Mild frequency shift in second half so FLUSS has a real structural boundary
    let wave = if i < n / 2 {
      p1 * p1 - 0.75 * p2
    } else {
      0.5 * p2 * p2 + 1.25 * p1
    }
    out[i] = wave + (u - 0.5) * 0.4
  }
  out
}

///|
fn main {
  let args = @env.args()
  let mut n = 4096
  let mut m = 32
  let parsed : Array[Int32] = []
  for i in 0..<args.length() {
    match parse_pos_int(args[i]) {
      Some(v) => parsed.push(v)
      None => ()
    }
  }
  if parsed.length() >= 1 {
    n = parsed[0]
  }
  if parsed.length() >= 2 {
    m = parsed[1]
  }

  let series = make_series(n)
  let mp = try! @stump.stump(series, m)
  let motifs = try! @stump.top_motifs(mp, series, 1)
  let discords = try! @stump.top_discords(mp, 1)
  let seg = try! mp.fluss(2, excl_factor=3)

  let prof = mp.profile()
  let idx = mp.index()
  let mut prof_sum = 0.0
  let mut idx_xor = 0
  for k in 0..<prof.length() {
    if !prof[k].is_inf() {
      prof_sum += prof[k]
    }
    idx_xor = idx_xor ^ (idx[k] * (k + 1))
  }
  let (ma, mb) = motifs.motifs()[0].primary_pair()
  let disc_i = discords.discords()[0].index()
  let cut = seg.regime_locations()[0]
  println(
    "{\"n\":\{n},\"m\":\{m},\"evaluated_pairs\":\{mp.evaluated_pairs()},\"motif_a\":\{ma},\"motif_b\":\{mb},\"discord_idx\":\{disc_i},\"regime_cut\":\{cut},\"index_xor\":\{idx_xor},\"profile_sum\":\{prof_sum}}",
  )
}
