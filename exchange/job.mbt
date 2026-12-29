///|
#derive(Debug)
priv suberror RequestError {
  BadRequest(String)
}

///|
/// Execute a bounded JSON Matrix Profile job. Always returns an `ok` / `error` JSON envelope.
/// Non-finite distances (`+Infinity`) are serialized as JSON `null` for strict RFC 8259 compliance.
pub fn execute_json(text : String) -> String {
  try {
    let mut bytes = 0
    let mut depth = 0
    let mut quoted = false
    let mut escaped = false
    for c in text.iter() {
      let code = c.to_int()
      bytes += if code <= 0x7f {
        1
      } else if code <= 0x7ff {
        2
      } else if code <= 0xffff {
        3
      } else {
        4
      }
      if bytes > 16 * 1024 * 1024 {
        raise BadRequest("input exceeds 16 MiB")
      }
      if quoted {
        if escaped {
          escaped = false
        } else if c == '\\' {
          escaped = true
        } else if c == '"' {
          quoted = false
        }
      } else if c == '"' {
        quoted = true
      } else if c == '[' || c == '{' {
        depth += 1
        if depth > 16 {
          raise BadRequest("JSON nesting exceeds 16")
        }
      } else if c == ']' || c == '}' {
        depth -= 1
      }
    }
    execute(@json.parse(text)).stringify()
  } catch {
    e =>
      Json::object(
        Map([("ok", Json::boolean(false)), ("error", Json::string("\{e}"))]),
      ).stringify()
  }
}

///|
fn as_object(value : Json) -> Map[String, Json] raise RequestError {
  match value {
    Object(fields) => fields
    _ => raise BadRequest("expected a JSON object")
  }
}

///|
fn check_keys(
  fields : Map[String, Json],
  allowed : Array[String],
) -> Unit raise RequestError {
  for key in fields.keys() {
    if !allowed.contains(key) {
      raise BadRequest("unknown field: \{key}")
    }
  }
}

///|
fn as_string(value : Json) -> String raise RequestError {
  match value {
    String(s) => s
    _ => raise BadRequest("expected a string")
  }
}

///|
fn as_bool(value : Json) -> Bool raise RequestError {
  match value {
    True => true
    False => false
    _ => raise BadRequest("expected a boolean")
  }
}

///|
fn as_finite_number(value : Json) -> Double raise RequestError {
  match value {
    Number(n, ..) if !n.is_nan() && !n.is_inf() => n
    _ => raise BadRequest("expected a finite number")
  }
}

///|
fn as_int(value : Json) -> Int32 raise RequestError {
  let n = as_finite_number(value)
  if n < -100_000_000.0 || n > 100_000_000.0 || n.to_int().to_double() != n {
    raise BadRequest("expected an exact integer")
  }
  n.to_int()
}

///|
fn as_int64(value : Json) -> Int64 raise RequestError {
  let n = as_finite_number(value)
  if n < -9.0e15 || n > 9.0e15 || n.to_int64().to_double() != n {
    raise BadRequest("expected an exact 53-bit integer")
  }
  n.to_int64()
}

///|
fn as_series(value : Json) -> Array[Double] raise RequestError {
  match value {
    Array(items) => {
      let out = Array::make(items.length(), 0.0)
      for i, item in items {
        out[i] = match item {
          Null => 0.0 / 0.0
          Number(n, ..) => n
          _ => raise BadRequest("series element at \{i} must be number or null")
        }
      }
      out
    }
    _ => raise BadRequest("expected an array of numbers/nulls")
  }
}

///|
fn as_int_array(value : Json) -> Array[Int32] raise RequestError {
  match value {
    Array(items) => {
      let out = Array::make(items.length(), 0)
      for i, item in items {
        out[i] = as_int(item)
      }
      out
    }
    _ => raise BadRequest("expected an array of integers")
  }
}

///|
fn json_num_or_null(v : Double) -> Json {
  if v.is_nan() || v.is_inf() {
    Json::null()
  } else {
    Json::number(v)
  }
}

///|
fn json_double_array(arr : Array[Double]) -> Json {
  let out : Array[Json] = []
  for v in arr {
    out.push(json_num_or_null(v))
  }
  Json::array(out)
}

///|
fn json_int_array(arr : Array[Int32]) -> Json {
  let out : Array[Json] = []
  for v in arr {
    out.push(Json::number(v.to_double()))
  }
  Json::array(out)
}

///|
fn stop_name(s : @stump.StopReason) -> String {
  match s {
    @stump.Completed => "Completed"
    @stump.TargetKReached => "TargetKReached"
    @stump.ExhaustedCandidates => "ExhaustedCandidates"
  }
}

///|
fn parse_config(fields : Map[String, Json]) -> @stump.StumpConfig raise {
  match fields.get("config") {
    None => @stump.StumpConfig::default()
    Some(raw) => {
      let cfg_obj = as_object(raw)
      check_keys(cfg_obj, [
        "exclusion_zone", "sigma_threshold", "max_series_length", "max_pair_evaluations",
        "max_history_windows",
      ])
      let ez = match cfg_obj.get("exclusion_zone") {
        None | Some(Null) => None
        Some(v) => Some(as_int(v))
      }
      let sigma = match cfg_obj.get("sigma_threshold") {
        None => 1.0e-7
        Some(v) => as_finite_number(v)
      }
      let max_len = match cfg_obj.get("max_series_length") {
        None => 100_000
        Some(v) => as_int(v)
      }
      let max_pairs = match cfg_obj.get("max_pair_evaluations") {
        None => 200_000_000L
        Some(v) => as_int64(v)
      }
      let max_hist = match cfg_obj.get("max_history_windows") {
        None => 100_000
        Some(v) => as_int(v)
      }
      @stump.StumpConfig::new(
        exclusion_zone=ez,
        sigma_threshold=sigma,
        max_series_length=max_len,
        max_pair_evaluations=max_pairs,
        max_history_windows=max_hist,
      )
    }
  }
}

///|
fn encode_mp(mp : @stump.MatrixProfile) -> Map[String, Json] {
  Map([
    ("window_size", Json::number(mp.window_size().to_double())),
    ("exclusion_zone", Json::number(mp.exclusion_zone().to_double())),
    ("length", Json::number(mp.length().to_double())),
    ("valid_windows", Json::number(mp.valid_windows().to_double())),
    ("flat_windows", Json::number(mp.flat_windows().to_double())),
    ("evaluated_pairs", Json::number(mp.evaluated_pairs().to_double())),
    ("profile", json_double_array(mp.profile())),
    ("index", json_int_array(mp.index())),
    ("left_profile", json_double_array(mp.left_profile())),
    ("left_index", json_int_array(mp.left_index())),
    ("right_profile", json_double_array(mp.right_profile())),
    ("right_index", json_int_array(mp.right_index())),
  ])
}

///|
fn execute(root : Json) -> Json raise {
  let fields = as_object(root)
  let fmt = match fields.get("format") {
    Some(v) => as_string(v)
    None => raise BadRequest("missing required field: format")
  }
  if fmt != "moonstump/1" {
    raise BadRequest("unsupported format: \{fmt}")
  }
  let mode = match fields.get("mode") {
    Some(v) => as_string(v)
    None => raise BadRequest("missing required field: mode")
  }
  let config = parse_config(fields)

  match mode {
    "mass" => {
      check_keys(fields, ["format", "mode", "query", "series", "config"])
      let query_raw = match fields.get("query") {
        Some(v) => as_series(v)
        None => raise BadRequest("missing field: query")
      }
      let series = match fields.get("series") {
        Some(v) => as_series(v)
        None => raise BadRequest("missing field: series")
      }
      let dp = @stump.distance_profile(query_raw, series, config~)
      Json::object(
        Map([
          ("ok", Json::boolean(true)),
          ("mode", Json::string("mass")),
          ("length", Json::number(dp.length().to_double())),
          ("valid_candidates", Json::number(dp.valid_candidates().to_double())),
          ("nearest_index", Json::number(dp.nearest_index().to_double())),
          ("nearest_distance", json_num_or_null(dp.nearest_distance())),
          ("distances", json_double_array(dp.distances())),
        ]),
      )
    }
    "stump" => {
      check_keys(fields, [
        "format", "mode", "series", "window_size", "top_k_motifs", "top_k_discords",
        "max_matches", "config",
      ])
      let series = match fields.get("series") {
        Some(v) => as_series(v)
        None => raise BadRequest("missing field: series")
      }
      let m = match fields.get("window_size") {
        Some(v) => as_int(v)
        None => raise BadRequest("missing field: window_size")
      }
      let mp = @stump.stump(series, m, config~)
      let out = encode_mp(mp)
      out["ok"] = Json::boolean(true)
      out["mode"] = Json::string("stump")

      match fields.get("top_k_motifs") {
        None => ()
        Some(kv) => {
          let k = as_int(kv)
          let max_matches = match fields.get("max_matches") {
            None => 10
            Some(mv) => as_int(mv)
          }
          let mrep = @stump.top_motifs(mp, series, k, max_matches~, config~)
          let m_arr : Array[Json] = []
          for g in mrep.motifs() {
            let (pa, pb) = g.primary_pair()
            m_arr.push(
              Json::object(
                Map([
                  ("primary_a", Json::number(pa.to_double())),
                  ("primary_b", Json::number(pb.to_double())),
                  ("distance", json_num_or_null(g.distance())),
                  ("occurrences", json_int_array(g.occurrences())),
                  (
                    "occurrence_distances",
                    json_double_array(g.occurrence_distances()),
                  ),
                ]),
              ),
            )
          }
          out["motifs"] = Json::object(
            Map([
              ("stop_reason", Json::string(stop_name(mrep.stop_reason()))),
              ("items", Json::array(m_arr)),
            ]),
          )
        }
      }

      match fields.get("top_k_discords") {
        None => ()
        Some(kv) => {
          let k = as_int(kv)
          let drep = @stump.top_discords(mp, k)
          let d_arr : Array[Json] = []
          for d in drep.discords() {
            d_arr.push(
              Json::object(
                Map([
                  ("index", Json::number(d.index().to_double())),
                  (
                    "nearest_neighbor_index",
                    Json::number(d.nearest_neighbor_index().to_double()),
                  ),
                  ("distance", json_num_or_null(d.distance())),
                ]),
              ),
            )
          }
          out["discords"] = Json::object(
            Map([
              ("stop_reason", Json::string(stop_name(drep.stop_reason()))),
              (
                "skipped_invalid",
                Json::number(drep.skipped_invalid().to_double()),
              ),
              ("items", Json::array(d_arr)),
            ]),
          )
        }
      }
      Json::object(out)
    }
    "stump_ab" => {
      check_keys(fields, [
        "format", "mode", "series", "series_b", "window_size", "config",
      ])
      let series_a = match fields.get("series") {
        Some(v) => as_series(v)
        None => raise BadRequest("missing field: series")
      }
      let series_b = match fields.get("series_b") {
        Some(v) => as_series(v)
        None => raise BadRequest("missing field: series_b")
      }
      let m = match fields.get("window_size") {
        Some(v) => as_int(v)
        None => raise BadRequest("missing field: window_size")
      }
      let ab = @stump.stump_ab(series_a, series_b, m, config~)
      Json::object(
        Map([
          ("ok", Json::boolean(true)),
          ("mode", Json::string("stump_ab")),
          ("window_size", Json::number(ab.window_size().to_double())),
          ("length_a", Json::number(ab.length_a().to_double())),
          ("length_b", Json::number(ab.length_b().to_double())),
          ("valid_windows_a", Json::number(ab.valid_windows_a().to_double())),
          ("valid_windows_b", Json::number(ab.valid_windows_b().to_double())),
          ("evaluated_pairs", Json::number(ab.evaluated_pairs().to_double())),
          ("profile_ab", json_double_array(ab.profile_ab())),
          ("index_ab", json_int_array(ab.index_ab())),
          ("profile_ba", json_double_array(ab.profile_ba())),
          ("index_ba", json_int_array(ab.index_ba())),
        ]),
      )
    }
    "stumpi" => {
      check_keys(fields, [
        "format", "mode", "series", "stream", "window_size", "egress", "config",
      ])
      let series = match fields.get("series") {
        Some(v) => as_series(v)
        None => raise BadRequest("missing field: series")
      }
      let stream_vals = match fields.get("stream") {
        Some(v) => as_series(v)
        None => raise BadRequest("missing field: stream")
      }
      let m = match fields.get("window_size") {
        Some(v) => as_int(v)
        None => raise BadRequest("missing field: window_size")
      }
      let egress = match fields.get("egress") {
        None => false
        Some(v) => as_bool(v)
      }
      let st = @stump.Stumpi::new(series, m, egress~, config~)
      let steps : Array[Json] = []
      for x in stream_vals {
        let rep = st.update(x)
        steps.push(
          Json::object(
            Map([
              ("step_count", Json::number(rep.step_count().to_double())),
              ("profile_length", Json::number(rep.profile_length().to_double())),
              ("latest_distance", json_num_or_null(rep.latest_distance())),
              ("latest_index", Json::number(rep.latest_index().to_double())),
              (
                "latest_left_distance",
                json_num_or_null(rep.latest_left_distance()),
              ),
              (
                "latest_left_index",
                Json::number(rep.latest_left_index().to_double()),
              ),
              (
                "evicted_repairs",
                Json::number(rep.evicted_repairs().to_double()),
              ),
            ]),
          ),
        )
      }
      let snap = encode_mp(st.snapshot())
      Json::object(
        Map([
          ("ok", Json::boolean(true)),
          ("mode", Json::string("stumpi")),
          ("egress", Json::boolean(egress)),
          ("steps", Json::array(steps)),
          ("snapshot", Json::object(snap)),
        ]),
      )
    }
    "fluss" => {
      check_keys(fields, [
        "format", "mode", "mp_index", "series", "window_size", "subseq_len", "num_regimes",
        "excl_factor", "custom_iac", "config",
      ])
      let num_regimes = match fields.get("num_regimes") {
        Some(v) => as_int(v)
        None => raise BadRequest("missing field: num_regimes")
      }
      let excl_factor = match fields.get("excl_factor") {
        None => 5
        Some(v) => as_int(v)
      }
      let custom_iac = match fields.get("custom_iac") {
        None | Some(Null) => None
        Some(v) => Some(as_series(v))
      }
      let (mp_idx, l_win) = match fields.get("mp_index") {
        Some(iv) => {
          let sub_l = match fields.get("subseq_len") {
            Some(sv) => as_int(sv)
            None =>
              match fields.get("window_size") {
                Some(wv) => as_int(wv)
                None => raise BadRequest("missing field: subseq_len")
              }
          }
          (as_int_array(iv), sub_l)
        }
        None => {
          let series = match fields.get("series") {
            Some(v) => as_series(v)
            None => raise BadRequest("missing field: series or mp_index")
          }
          let m = match fields.get("window_size") {
            Some(v) => as_int(v)
            None => raise BadRequest("missing field: window_size")
          }
          let mp = @stump.stump(series, m, config~)
          let sub_l = match fields.get("subseq_len") {
            Some(sv) => as_int(sv)
            None => m
          }
          (mp.index(), sub_l)
        }
      }
      let res = @stump.fluss(
        mp_idx,
        l_win,
        num_regimes,
        excl_factor~,
        custom_iac~,
      )
      Json::object(
        Map([
          ("ok", Json::boolean(true)),
          ("mode", Json::string("fluss")),
          ("exclusion_zone", Json::number(res.exclusion_zone().to_double())),
          ("stop_reason", Json::string(stop_name(res.stop_reason()))),
          ("regime_locations", json_int_array(res.regime_locations())),
          ("arc_counts", json_int_array(res.arc_counts())),
          ("ideal_arc_curve", json_double_array(res.ideal_arc_curve())),
          ("cac", json_double_array(res.cac())),
        ]),
      )
    }
    _ => raise BadRequest("unsupported mode: \{mode}")
  }
}
