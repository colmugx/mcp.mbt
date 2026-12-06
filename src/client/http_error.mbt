///|
fn http_peer_error(body : String, expected : RId) -> Err raise Err {
  let v = @validation.parse_json(body)
  guard v is Object(f) &&
    f.get("jsonrpc") == Some(Json::string("2.0")) &&
    !f.contains("method") &&
    !f.contains("result") &&
    f.get("id") is Some(id) &&
    RId::from_json(id) == expected &&
    f.get("error") is Some(err) else {
    raise InvalidRequest(
      "HTTP error response must match the originating JSON-RPC request",
    )
  }
  Err::from_jsonrpc_error(err)
}
