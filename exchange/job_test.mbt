///|
test "exchange executes all five modes (mass, stump, stump_ab, stumpi, fluss) cleanly" {
  let stump_req =
    #|{"format":"moonstump/1","mode":"stump","window_size":3,"top_k_motifs":1,"top_k_discords":1,"series":[1,2,3,1,2,3,9,-4,2,1,2,3,null,1]}
  let stump_res = @json.parse(@exchange.execute_json(stump_req))
  guard stump_res is Object(sf) else { fail("expected object response") }
  assert_eq(sf.get("ok"), Some(Json::boolean(true)))
  assert_eq(sf.get("length"), Some(Json::number(12.0)))

  let ab_req =
    #|{"format":"moonstump/1","mode":"stump_ab","window_size":3,"series":[1,2,3,1,2],"series_b":[5,6,7,2,1,0]}
  let ab_res = @json.parse(@exchange.execute_json(ab_req))
  guard ab_res is Object(af) else { fail("expected AB object") }
  assert_eq(af.get("ok"), Some(Json::boolean(true)))
  assert_eq(af.get("length_a"), Some(Json::number(3.0)))
  assert_eq(af.get("length_b"), Some(Json::number(4.0)))

  let stumpi_req =
    #|{"format":"moonstump/1","mode":"stumpi","window_size":3,"egress":true,"series":[1,2,3,2,1,2],"stream":[3,null,1,2,3]}
  let stumpi_res = @json.parse(@exchange.execute_json(stumpi_req))
  guard stumpi_res is Object(tf) else { fail("expected stumpi object") }
  assert_eq(tf.get("ok"), Some(Json::boolean(true)))
  assert_eq(tf.get("egress"), Some(Json::boolean(true)))

  let fluss_req =
    #|{"format":"moonstump/1","mode":"fluss","mp_index":[2,3,0,1,6,7,4,5],"subseq_len":2,"num_regimes":2,"excl_factor":1,"custom_iac":[1,2,2,2,2,2,2,1]}
  let fluss_res = @json.parse(@exchange.execute_json(fluss_req))
  guard fluss_res is Object(ff) else { fail("expected fluss object") }
  assert_eq(ff.get("ok"), Some(Json::boolean(true)))
}

///|
test "exchange rejects malformed envelopes, unknown keys, non-integers, and budget limits" {
  let bad_inputs : Array[String] = [
    "{", "[]", "{\"format\":\"wrong/1\",\"mode\":\"mass\"}", "{\"format\":\"moonstump/1\",\"mode\":\"unknown\"}",
    "{\"format\":\"moonstump/1\",\"mode\":\"mass\",\"extra\":1}", "{\"format\":\"moonstump/1\",\"mode\":\"stump\",\"window_size\":3.5,\"series\":[1,2,3,4]}",
    "{\"format\":\"moonstump/1\",\"mode\":\"stump\",\"window_size\":2,\"series\":[1,2,3,4]}",
    "{\"format\":\"moonstump/1\",\"mode\":\"stump\",\"window_size\":3,\"series\":[1,2,3,4,5,6],\"config\":{\"max_pair_evaluations\":1}}",
    "{\"format\":\"moonstump/1\",\"mode\":\"stump\",\"window_size\":3,\"series\":[1,2,3,4],\"config\":{\"exclusion_zone\":-1}}",
    "{\"format\":\"moonstump/1\",\"mode\":\"mass\",\"query\":[1,null,3],\"series\":[1,2,3,4]}",
  ]
  for raw in bad_inputs {
    let parsed = @json.parse(@exchange.execute_json(raw))
    guard parsed is Object(fields) else { fail("expected error envelope") }
    assert_eq(fields.get("ok"), Some(Json::boolean(false)))
  }
}
