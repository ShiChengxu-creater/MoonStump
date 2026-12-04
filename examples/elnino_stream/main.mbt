///|
fn main {
  // Real NOAA monthly Sea Surface Temperatures 1978-1986 (108 months, covering 1982-83 Super El Nino)
  let sst : Array[Double] = [
    24.32, 25.77, 25.39, 24.73, 23.15, 21.89, 21.01, 19.66, 19.98, 20.22, 21.62,
    22.94, 24.71, 25.6, 25.93, 25.58, 24.52, 23.28, 21.79, 21.05, 21.15, 21.43, 21.95,
    22.97, 24.35, 25.73, 26.46, 25.71, 24.46, 22.88, 21.26, 20.57, 20.45, 20.43,
    21.23, 22.34, 22.98, 24.9, 25.94, 24.89, 23.9, 22.57, 21.1, 20.03, 20.09, 20.58,
    21.26, 22.6, 24.36, 25.42, 25.4, 24.96, 24.21, 23.35, 22.5, 21.89, 22.04, 22.88,
    24.57, 25.89, 27.25, 28.23, 28.85, 28.82, 28.37, 27.43, 25.73, 23.88, 22.26,
    22.22, 22.21, 23.19, 24.32, 25.12, 25.75, 25.4, 23.58, 22.3, 21.53, 20.64, 20.73,
    20.62, 21.7, 22.47, 23.84, 24.83, 25.6, 24.28, 22.67, 21.84, 20.75, 19.9, 19.86,
    20.26, 20.97, 22.49, 24.31, 25.9, 25.78, 24.86, 23.35, 22.03, 21.64, 21.07, 21.13,
    21.46, 22.17, 23.53,
  ]
  let m = 12
  let warmup = 48
  let init : Array[Double] = []
  for i in 0..<warmup {
    init.push(sst[i])
  }
  let stream = try! @stump.Stumpi::new(init, m, egress=true)
  let mut peak_step = -1
  let mut peak_dist = -1.0
  for t in warmup..<sst.length() {
    let rep = try! stream.update(sst[t])
    if rep.latest_left_distance() > peak_dist {
      peak_dist = rep.latest_left_distance()
      peak_step = rep.step_count()
    }
  }
  let tail_win : Array[Double] = []
  for i in (sst.length() - warmup)..<sst.length() {
    tail_win.push(sst[i])
  }
  let batch = try! @stump.stump(tail_win, m)
  let sp = stream.snapshot().profile()
  let bp = batch.profile()
  for k in 0..<sp.length() {
    if (sp[k] - bp[k]).abs() > 1.0e-7 {
      abort("sliding egress snapshot diverged from batch stump")
    }
  }
  // AB-Join between 1978-1981 baseline and 1982-1986 El Nino period
  let second_half : Array[Double] = []
  for i in warmup..<sst.length() {
    second_half.push(sst[i])
  }
  let ab = try! @stump.stump_ab(init, second_half, m)
  println(
    "elnino_stream: steps=\{stream.step_count()} peak_step=\{peak_step} ab_pairs=\{ab.evaluated_pairs()}",
  )
}
