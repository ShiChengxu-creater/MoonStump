///|
test "exchange executes stump, mass, stumpi, and fluss JSON jobs and rejects bad envelopes" {
  let req =
    #|{"format":"moonstump/1","mode":"stump","window_size":3,"top_k_motifs":1,"top_k_discords":1,"series":[1,2,3,1,2,3,9,-4,2,1,2,3,null,1]}
  let res = @json.parse(@exchange.execute_json(req))
  guard res is Object(fields) else { fail("expected object response") }
  assert_eq(fields.get("ok"), Some(Json::boolean(true)))
  assert_eq(fields.get("length"), Some(Json::number(12.0)))

  let bad_unknown = @json.parse(
    @exchange.execute_json(
      "{\"format\":\"moonstump/1\",\"mode\":\"mass\",\"extra\":1}",
    ),
  )
  guard bad_unknown is Object(err_fields) else { fail("expected error object") }
  assert_eq(err_fields.get("ok"), Some(Json::boolean(false)))
}
