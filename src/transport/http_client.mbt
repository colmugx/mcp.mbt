///|
type HCT = HttpClientTransport

///|
pub struct HttpClientTransport {
  base_url : String
  auth_token : String?
  mut closed : Bool
  pending_responses : @async.Queue[(String, Json)]
  extra_headers : Array[(String, String)]
  tool_header_schemas : Map[String, Array[(Array[String], String)]]
}

///|
pub fn HCT::set_tool_header_schemas(
  s : Self,
  schemas : Map[String, Array[(Array[String], String)]],
) -> Unit {
  for k, v in schemas {
    s.tool_header_schemas[k] = v
  }
}

///|
pub fn HCT::HttpClientTransport(
  base_url : String,
  auth_token~ : String = "",
  extra_headers~ : Array[(String, String)] = [],
) -> HCT {
  {
    base_url,
    auth_token: if auth_token == "" {
      None
    } else {
      Some(auth_token)
    },
    closed: false,
    pending_responses: @async.Queue(kind=Unbounded),
    extra_headers,
    tool_header_schemas: Map([]),
  }
}

///|
pub async fn HCT::send(s : Self, message : String) -> Unit {
  s.send_impl(
    message,
    @validation.parse_json(message) catch {
      _ => Json::null()
    },
  )
}

///|
pub async fn HCT::send_json(s : Self, parsed : Json) -> Unit {
  validate_jsonrpc_value(parsed)
  s.send_impl(parsed.stringify(), parsed)
}

///|
async fn HCT::send_impl(s : Self, message : String, parsed : Json) -> Unit {
  let _ = if s.closed {
    raise @types.InvalidState("Cannot send on closed transport")
  }
  let body_bytes = @utf8.encode(message)
  let mn = if parsed is { "method": String(m), .. } { Some(m) } else { None }
  let (name, rid) = (json_name_field(parsed), request_id_from_json(parsed))
  let headers : @http.Headers = Default::default()
  headers["Content-Type"] = "application/json"
  headers["Accept"] = "application/json, text/event-stream"
  headers["Content-Length"] = body_bytes.length().to_string()
  headers["MCP-Protocol-Version"] = @types.ProtocolVersion
  let _ = if mn is Some(m) { headers["Mcp-Method"] = m }
  let _ = if name is Some(n) { headers["Mcp-Name"] = encode_header_value(n) }
  if mn is Some("tools/call") &&
    name is Some(tn) &&
    s.tool_header_schemas.get(tn) is Some(scs) {
    for sc in scs {
      let _ = if extract_argument_value_from_json(parsed, sc.0) is Some(v) {
        headers["Mcp-Param-" + sc.1] = encode_header_value(v)
      }
    }
  }
  let _ = if s.auth_token is Some(t) {
    headers["Authorization"] = "Bearer " + t
  }
  for kv in s.extra_headers {
    headers[kv.0] = kv.1
  }
  let client = @http.post_stream(s.base_url, headers~)
  defer client.close()
  client.write(body_bytes) catch {
    e => raise transport_write_error(e, "Failed to write body: ")
  }
  client.flush_partial_data()
  let resp = client.end_request()
  if resp.code == 401 {
    let w = resp.headers.get("www-authenticate").unwrap_or("")
    raise @types.Unauthorized(
      if w == "" {
        "HTTP 401 Unauthorized"
      } else {
        "HTTP 401 Unauthorized — WWW-Authenticate: " + w
      },
    )
  }
  let _ = if resp.code == 403 {
    raise @types.Forbidden("HTTP 403 Forbidden — insufficient permissions")
  }
  if resp.code >= 400 {
    let bs = @utf8.decode(client.read_all()) catch {
      e => raise transport_read_error(e, "Failed to read HTTP error response: ")
    }
    raise @types.HttpError(resp.code, bs)
  }
  let ct = resp.headers
    .get("content-type")
    .map(x => x.to_lower())
    .unwrap_or("application/json")
  if ct.contains("text/event-stream") {
    let rdr = SseEventReader::new(client)
    while true {
      let (d, id) = rdr.next()
      match sse_event_verdict(d, id) {
        Message(ej) => {
          let (kind, p) = check_http_response_decoded(ej, rid)
          s.pending_responses.put((ej, p)) catch {
            _ => ()
          }
          let _ = if kind is FinalResponse { break }
        }
        Skip => ()
        Eof =>
          raise @types.ReadError(
            "HTTP SSE stream ended before a final response",
          )
      }
    }
  } else {
    let body = client.read_all() catch {
      e => raise transport_read_error(e, "Failed to read response body: ")
    }
    let bs = @utf8.decode(body) catch {
      e => raise transport_read_error(e, "Failed to read response body: ")
    }
    let (kind, p) = check_http_response_decoded(bs, rid)
    guard kind is FinalResponse else {
      raise @types.ReadError(
        "Single JSON HTTP response must be a final response",
      )
    }
    s.pending_responses.put((bs, p)) catch {
      _ => ()
    }
  }
}

///|
pub async fn HCT::receive(s : Self) -> String? {
  s.receive_decoded().map(x => x.0)
}

///|
pub async fn HCT::receive_decoded(s : Self) -> (String, Json)? {
  let _ = if s.closed { return None }
  Some(s.pending_responses.get()) catch {
    e => if @async.is_being_cancelled() { raise e } else { None }
  }
}

///|
pub async fn HCT::send_notification(s : Self, n : Notif) -> Unit {
  let _ = if s.closed {
    raise @types.InvalidState("Cannot send on closed transport")
  }
  let body = @utf8.encode(n.to_jsonrpc_string())
  let headers : @http.Headers = Default::default()
  headers["Content-Type"] = "application/json"
  headers["Content-Length"] = body.length().to_string()
  headers["MCP-Protocol-Version"] = @types.ProtocolVersion
  headers["Mcp-Method"] = n.method_name
  let _ = if s.auth_token is Some(t) {
    headers["Authorization"] = "Bearer " + t
  }
  for kv in s.extra_headers {
    headers[kv.0] = kv.1
  }
  let client = @http.post_stream(s.base_url, headers~)
  defer client.close()
  try {
    client.write(body)
    client.flush_partial_data()
    ignore(client.end_request())
  } catch {
    _ => ()
  }
}

///|
pub fn HCT::close(s : Self) -> Unit {
  s.closed = true
  s.pending_responses.close(clear=true)
}

///|
fn json_name_field(j : Json) -> String? {
  guard j is { "method": String(m), "params": Object(p), .. } &&
    (m == "tools/call" || m == "resources/read" || m == "prompts/get") else {
    return None
  }
  if p.get(if m == "resources/read" { "uri" } else { "name" })
    is Some(String(s)) {
    Some(s)
  } else {
    None
  }
}

///|
pub fn extract_argument_value(body : String, path : Array[String]) -> String? {
  extract_argument_value_from_json(
    @validation.parse_json(body) catch {
      _ => return None
    },
    path,
  )
}

///|
fn extract_argument_value_from_json(j : Json, path : Array[String]) -> String? {
  guard j is { "params": { "arguments": args, .. }, .. } else { return None }
  match argument_at_path(args, path) {
    Some(String(s)) => Some(s)
    Some(Number(n, ..) as v) =>
      if @validation.is_safe_integer(v) {
        Some(n.to_int64().to_string())
      } else {
        None
      }
    Some(True) => Some("true")
    Some(False) => Some("false")
    _ => None
  }
}
