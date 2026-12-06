///|
fn fixed_key() -> Bytes {
  Bytes::make(32, b'\x42')
}

///|
let test_now : Int32 = 1_700_000_000

///|
fn future_expiry() -> Int32 {
  test_now + 3600
}

///|
fn past_expiry() -> Int32 {
  test_now - 3600
}

///|
test "requestState: seal/open round-trip returns the payload" {
  let codec = AesGcmStateCodec::with_key(fixed_key())
  let payload : RequestStatePayload = {
    principal: Some("alice"),
    expires_at: future_expiry(),
    request_method: "tools/call",
    params_digest: params_digest(
      Json::object({ "name": Json::string("get_weather") }),
    ),
    state: Json::object({ "step": Json::number(1.0) }),
  }
  let blob = codec.seal(payload, now=test_now)
  let ctx : RequestStateContext = {
    principal: Some("alice"),
    request_method: "tools/call",
    params: Json::object({ "name": Json::string("get_weather") }),
  }
  match codec.open(blob, ctx, now=test_now) {
    Some(p) => {
      assert_eq(p.request_method, "tools/call")
      match p.principal {
        Some(pr) => assert_eq(pr, "alice")
        None => panic()
      }
    }
    None => panic()
  }
}

///|
test "requestState: tampered authentication tag is rejected" {
  let codec = AesGcmStateCodec::with_key(fixed_key())
  let params = Json::object({})
  let payload : RequestStatePayload = {
    principal: None,
    expires_at: future_expiry(),
    request_method: "tools/call",
    params_digest: params_digest(params),
    state: Json::object({}),
  }
  let ctx : RequestStateContext = {
    principal: None,
    request_method: "tools/call",
    params,
  }
  let blob = codec.seal(payload, now=test_now)
  assert_true(codec.open(blob, ctx, now=test_now) is Some(_))
  let raw = base64url_decode(blob)
  let last = raw.length() - 1
  let changed_tag_byte : Bytes = [raw[last] ^ b'\x01']
  let tampered = base64url_encode(raw[:last].to_owned() + changed_tag_byte)
  assert_true(codec.open(tampered, ctx, now=test_now) is None)
}

///|
test "requestState: expired blob is rejected" {
  let codec = AesGcmStateCodec::with_key(fixed_key())
  let payload : RequestStatePayload = {
    principal: None,
    expires_at: past_expiry(),
    request_method: "tools/call",
    params_digest: params_digest(Json::object({})),
    state: Json::object({}),
  }
  let blob = codec.seal(payload, now=test_now)
  let ctx : RequestStateContext = {
    principal: None,
    request_method: "tools/call",
    params: Json::object({}),
  }
  match codec.open(blob, ctx, now=test_now) {
    Some(_) => panic()
    None => ()
  }
}

///|
test "requestState: principal mismatch is rejected" {
  let codec = AesGcmStateCodec::with_key(fixed_key())
  let payload : RequestStatePayload = {
    principal: Some("alice"),
    expires_at: future_expiry(),
    request_method: "tools/call",
    params_digest: params_digest(Json::object({})),
    state: Json::object({}),
  }
  let blob = codec.seal(payload, now=test_now)
  let ctx : RequestStateContext = {
    principal: Some("bob"),
    request_method: "tools/call",
    params: Json::object({}),
  }
  match codec.open(blob, ctx, now=test_now) {
    Some(_) => panic()
    None => ()
  }
}

///|
test "requestState: params mismatch is rejected" {
  let codec = AesGcmStateCodec::with_key(fixed_key())
  let original_params = Json::object({ "name": Json::string("get_weather") })
  let payload : RequestStatePayload = {
    principal: None,
    expires_at: future_expiry(),
    request_method: "tools/call",
    params_digest: params_digest(original_params),
    state: Json::object({}),
  }
  let blob = codec.seal(payload, now=test_now)
  let ctx : RequestStateContext = {
    principal: None,
    request_method: "tools/call",
    params: Json::object({ "name": Json::string("get_time") }),
  }
  match codec.open(blob, ctx, now=test_now) {
    Some(_) => panic()
    None => ()
  }
}

///|
test "requestState: anonymous principal round-trips" {
  let codec = AesGcmStateCodec::with_key(fixed_key())
  let payload : RequestStatePayload = {
    principal: None,
    expires_at: future_expiry(),
    request_method: "prompts/get",
    params_digest: params_digest(Json::object({})),
    state: Json::string("continuation"),
  }
  let blob = codec.seal(payload, now=test_now)
  let ctx : RequestStateContext = {
    principal: None,
    request_method: "prompts/get",
    params: Json::object({}),
  }
  match codec.open(blob, ctx, now=test_now) {
    Some(p) =>
      match p.state {
        String(s) => assert_eq(s, "continuation")
        _ => panic()
      }
    None => panic()
  }
}

///|
test "requestState: blob is base64url without standard padding" {
  let codec = AesGcmStateCodec::with_key(fixed_key())
  let payload : RequestStatePayload = {
    principal: None,
    expires_at: future_expiry(),
    request_method: "tools/call",
    params_digest: params_digest(Json::object({})),
    state: Json::object({}),
  }
  let blob = codec.seal(payload, now=test_now)
  ignore((assert_true(!blob.contains("+")), assert_true(!blob.contains("/"))))
  assert_true(!blob.contains("="))
}

///|
test "requestState: base64url round-trip preserves raw bytes" {
  let raw = Bytes::from_array([b'\xfb', b'\xff', b'\x00', b'\x01', b'\xfe'])
  let encoded = base64url_encode(raw)
  let decoded = base64url_decode(encoded)
  assert_eq(decoded, raw)
}

///|
test "requestState: base64url tampered character is rejected" {
  let raw = Bytes::from_array([b'\x00', b'\x01', b'\x02', b'\x03'])
  let encoded = base64url_encode(raw)
  let tampered = encoded.replace(old="A", new="B")
  let decoded = base64url_decode(tampered)
  assert_true(decoded != raw)
}

///|
test "invariant I2 & I4: canonical_json array nested object equivalence, control chars, and with_title cache invalidation" {
  let p1 : Json = { "items": [{ "b": 1, "a": 2 }] }
  let p2 : Json = { "items": [{ "a": 2, "b": 1 }] }
  assert_eq(params_digest(p1), params_digest(p2))
  let codec = AesGcmStateCodec::with_key(Bytes::make(32, b'\x11'))
  let blob = codec.seal(
    {
      principal: Some("u\u{01}ser"),
      expires_at: 100,
      request_method: "tools/call",
      params_digest: params_digest(p1),
      state: { "k": 1 },
    },
    now=10,
  )
  assert_true(
    codec.open(
      blob,
      {
        principal: Some("u\u{01}ser"),
        request_method: "tools/call",
        params: p2,
      },
      now=10,
    )
    is Some(_),
  )
  let s1 = MCPServer("srv", "1.0").with_tools()
  ignore(handle_tools_list(s1, RequestId::Int(1)))
  let s2 = s1.with_title("NewTitle").with_description("NewDesc")
  let r2 = handle_tools_list(s2, RequestId::Int(2))
  assert_true(r2.contains("NewTitle") && r2.contains("NewDesc"))
}
