///|
#derive(Eq, Debug)
pub(all) enum JsonRpcKind {
  Notification
  FinalResponse
  Other
}

///|
pub fn is_notification(body : Json) -> Bool {
  body is Object(o) && o.get("method") is Some(_) && o.get("id") is None
}

///|
pub fn classify_jsonrpc_message(message : String) -> JsonRpcKind {
  classify_jsonrpc_value(
    @validation.parse_json(message) catch {
      _ => return Other
    },
  )
}

///|
fn classify_jsonrpc_value(j : Json) -> JsonRpcKind {
  guard j is Object(o) else { return Other }
  if o.contains("method") && !o.contains("id") {
    Notification
  } else if o.contains("id") && (o.contains("result") || o.contains("error")) {
    FinalResponse
  } else {
    Other
  }
}

///|
pub fn jsonrpc_error_code(message : String) -> Int32? {
  jsonrpc_value_error_code(
    @validation.parse_json(message) catch {
      _ => return None
    },
  )
}

///|
fn jsonrpc_value_error_code(j : Json) -> Int32? {
  guard j is { "error": { "code": v, .. }, .. } else { return None }
  @types.JsonInteger::from_json(v).as_int() catch {
    _ => None
  }
}

///|
fn check_http_response_decoded(
  message : String,
  expected : Json?,
) -> (JsonRpcKind, Json) raise TErr {
  let v = @validation.parse_json(message) catch {
    _ => raise @types.ReadError("Invalid JSON in HTTP response")
  }
  guard v is Object(f) && f.get("jsonrpc") == Some(Json::string("2.0")) else {
    raise @types.ReadError("HTTP response must be a JSON-RPC 2.0 message")
  }
  if f.get("method") is Some(String(_)) &&
    !f.contains("id") &&
    !f.contains("result") &&
    !f.contains("error") {
    return (Notification, v)
  }
  guard !f.contains("method") &&
    f.contains("result") != f.contains("error") &&
    f.get("id") is Some(id) &&
    expected is Some(exp) else {
    raise @types.ReadError(
      "HTTP response stream cannot contain independent requests or malformed responses",
    )
  }
  let ok = (@types.RequestId::from_json(id) == @types.RequestId::from_json(exp)) catch {
    _ => false
  }
  let _ = if !ok {
    raise @types.ReadError(
      "HTTP response id does not match its originating request",
    )
  }
  (FinalResponse, v)
}

///|
pub fn sse_event_line(json : String) -> String {
  "data: " + json + "\n\n"
}

///|
pub fn request_id_from_json(j : Json) -> Json? {
  guard j is { "id": v, .. } else { return None }
  Some(@types.RequestId::from_json(v).to_json()) catch {
    _ => None
  }
}

///|
pub fn request_id_from_body(body : String) -> Json? {
  request_id_from_json(@validation.parse_json(body) catch { _ => return None })
}

///|
fn jsonrpc_error_body(error : Err, id~ : Json?) -> String {
  let r : Map[String, Json] = {
    "jsonrpc": "2.0",
    "error": error.to_jsonrpc_error(),
  }
  let _ = if id is Some(id) { r["id"] = id }
  Json::object(r).stringify()
}

///|
pub fn header_mismatch_error(detail : String, body~ : String) -> String {
  jsonrpc_error_body(
    @types.HeaderMismatch(detail),
    id=request_id_from_body(body),
  )
}

///|
pub fn invalid_params_error(detail : String, body~ : String) -> String {
  jsonrpc_error_body(
    @types.InvalidParams(detail),
    id=request_id_from_body(body),
  )
}

///|
pub fn unsupported_protocol_version_error(
  requested : String,
  body~ : String,
) -> String {
  jsonrpc_error_body(
    unsupported_protocol_version(requested),
    id=request_id_from_body(body),
  )
}

///|
fn unsupported_protocol_version(requested : String) -> Err {
  @types.UnsupportedProtocolVersion(
    "Unsupported protocol version",
    supported=[@types.ProtocolVersion],
    requested~,
  )
}
