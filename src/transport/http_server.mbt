///|
pub struct HttpTransport {
  port : Int32
  endpoint_path : String
  auth : AuthConfig?
  keepalive_interval_ms : Int32
  tool_schema_resolver : Ref[(String) -> Json?]
  pending_requests : @async.Queue[DecodedHttpRequest]
  pending_reply_queues : Map[String, @async.Queue[String]]
}

///|
pub fn HttpTransport::HttpTransport(
  port~ : Int32 = 4240,
  endpoint_path~ : String = "/mcp",
  keepalive_interval_ms~ : Int32 = 15000,
) -> HttpTransport {
  guard keepalive_interval_ms > 0 else {
    abort("SSE keepalive interval must be positive")
  }
  {
    port,
    endpoint_path,
    auth: None,
    keepalive_interval_ms,
    tool_schema_resolver: Ref(fn(_) { None }),
    pending_requests: @async.Queue(kind=Unbounded),
    pending_reply_queues: {},
  }
}

///|
/// Attach a live tool-schema lookup before serving calls; MCPServer installs its registry.
pub fn HttpTransport::set_tool_schema_resolver(
  self : HttpTransport,
  resolver : (String) -> Json?,
) -> Unit {
  self.tool_schema_resolver.val = resolver
}

///|
fn id_key_from_json(value : Json) -> String? {
  Some(@types.RequestId::from_json(value).key()) catch {
    _ => None
  }
}

///|
fn id_key_from_message(message : String) -> String? {
  let json = @validation.parse_json(message) catch { _ => return None }
  if json is Object(obj) {
    match obj.get("id") {
      Some(id) => id_key_from_json(id)
      None => None
    }
  } else {
    None
  }
}

///|
pub fn HttpTransport::with_auth(
  self : HttpTransport,
  auth : AuthConfig,
) -> HttpTransport {
  { ..self, auth: Some(auth), }
}

///|
/// `@stdio.stderr` wraps one IO handle: two overlapping writes abort the
/// runtime (`guard! handle.write is Idle` in the async event loop), so
/// concurrent HttpTransport instances (or concurrent request handlers)
/// serialize their diagnostic logging through this try-lock. A busy lock
/// drops the line — logging here is best-effort, every write is already
/// `catch`-guarded.
let stderr_log_busy : Ref[Bool] = Ref(false)

///|
/// Best-effort, concurrency-safe stderr log line.
async fn log_stderr(line : String) -> Unit noraise {
  if stderr_log_busy.val {
    return
  }
  stderr_log_busy.val = true
  let _ = @stdio.stderr.text.write(line) catch { _ => () }
  stderr_log_busy.val = false
}

///|
pub async fn HttpTransport::start(
  self : HttpTransport,
) -> Unit raise @types.TransportError {
  let addr = "127.0.0.1:" + self.port.to_string()
  log_stderr("[HttpTransport] Binding to " + addr + self.endpoint_path + "\n")
  let server = @http.Server(@socket.Addr::parse(addr), reuse_addr=true) catch {
    e => raise @types.WriteError("Failed to create server: " + e.to_string())
  }
  log_stderr("[HttpTransport] Streamable HTTP server ready\n")
  server.run_forever(async fn(req, conn) {
    // Protected Resource Metadata endpoint (RFC 9728)
    if req.path == "/.well-known/oauth-protected-resource" {
      match self.auth {
        Some(auth) => {
          let resource = "http://127.0.0.1:" +
            self.port.to_string() +
            self.endpoint_path
          let servers_json = auth.authorization_servers
            .map(fn(s) { "\"" + s + "\"" })
            .join(", ")
          let metadata = "{\"resource\":\"" +
            resource +
            "\",\"authorization_servers\":[" +
            servers_json +
            "]}"
          conn.send_response(200, "OK", extra_headers={
            "Content-Type": "application/json",
            "Cache-Control": "max-age=3600",
          })
          conn.text.write_string(metadata)
          conn.end_response()
          return
        }
        None => {
          conn.send_response(404, "Not Found")
          conn.end_response()
          return
        }
      }
    }
    if req.path != self.endpoint_path {
      conn.send_response(404, "Not Found")
      conn.end_response()
      return
    }
    // Origin validation for DNS rebinding prevention (spec
    // basic/transports/streamable-http#security-endpoint): every request to
    // the MCP endpoint is checked, with or without configured auth. An
    // explicit allowlist wins; otherwise only loopback origins pass by
    // default. Requests without an Origin header are non-browser clients
    // and are allowed.
    let allowed_origins = match self.auth {
      Some(auth) => auth.allowed_origins
      None => None
    }
    match req.headers.get("origin") {
      Some(origin) =>
        if !origin_allowed(origin, allowed_origins) {
          conn.send_response(403, "Forbidden", extra_headers={
            "Content-Type": "application/json",
          })
          conn.text.write_string("{\"error\":\"invalid_origin\"}")
          conn.end_response()
          return
        }
      None => ()
    }
    // Auth validation (when configured)
    let principal = match self.auth {
      Some(auth) => {
        // Token validation
        let auth_header = match req.headers.get("authorization") {
          Some(h) => h
          None => ""
        }
        if !auth_header.has_prefix("Bearer ") {
          let www_auth = "Bearer resource_metadata=\"" +
            auth.resource_metadata_url +
            "\""
          let www_auth_full = match auth.required_scopes {
            Some(scopes) => www_auth + ", scope=\"" + scopes + "\""
            None => www_auth
          }
          conn.send_response(401, "Unauthorized", extra_headers={
            "WWW-Authenticate": www_auth_full,
          })
          conn.end_response()
          return
        }
        let token = auth_header[7:].trim().to_owned()
        let authenticated = (auth.authenticate)(token)
        if authenticated is None {
          let www_auth = "Bearer resource_metadata=\"" +
            auth.resource_metadata_url +
            "\", error=\"invalid_token\""
          conn.send_response(401, "Unauthorized", extra_headers={
            "WWW-Authenticate": www_auth,
          })
          conn.end_response()
          return
        }
        authenticated
      }
      None => None
    }
    log_stderr("[HttpTransport] Request to " + req.path + "\n")
    match req.meth {
      Post => {
        let message = @utf8.decode(conn.read_all()) catch {
          _ => {
            conn.send_response(400, "Bad Request")
            conn.end_response()
            return
          }
        }
        let parsed = @validation.parse_json(message) catch {
          error => {
            conn.send_response(400, "Bad Request", extra_headers={
              "Content-Type": "application/json",
            })
            conn.text.write_string(jsonrpc_error_body(error, id=None))
            conn.end_response()
            return
          }
        }
        guard parsed is Object(envelope) &&
          envelope.get("jsonrpc") == Some(Json::string("2.0")) &&
          envelope.get("method") is Some(String(_)) &&
          !envelope.contains("result") &&
          !envelope.contains("error") else {
          conn.send_response(400, "Bad Request", extra_headers={
            "Content-Type": "application/json",
          })
          conn.text.write_string(
            jsonrpc_error_body(
              @types.InvalidRequest(
                "HTTP POST body must be a single JSON-RPC request or notification",
              ),
              id=request_id_from_json(parsed),
            ),
          )
          conn.end_response()
          return
        }
        let is_notif = is_notification(parsed)
        self.validate_request_headers(req, parsed, is_notif~) catch {
          error => {
            conn.send_response(400, "Bad Request", extra_headers={
              "Content-Type": "application/json",
            })
            conn.text.write_string(
              jsonrpc_error_body(error, id=request_id_from_json(parsed)),
            )
            conn.end_response()
            return
          }
        }
        let reply_queue = @async.Queue(kind=Blocking(1))
        let cancellation_token = @runtime.CancellationToken::new()
        let completed = Ref(false)
        defer {
          if !completed.val {
            cancellation_token.cancel()
          }
          reply_queue.close(clear=true)
        }
        try {
          self.pending_requests.put({
            envelope: {
              message,
              reply: reply_queue,
              principal,
              cancellation_token,
            },
            parsed,
          })
          if is_notif {
            // JSON-RPC notification: accept and close immediately. The server
            // handler consumes the queued notification; no reply is expected.
            conn.send_response(202, "Accepted", extra_headers={
              "MCP-Protocol-Version": @types.ProtocolVersion,
            })
            conn.end_response()
          } else {
            // JSON-RPC request: per-request response, either single JSON or
            // an SSE stream scoped to this request.
            let first = reply_queue.get()
            let decoded = @validation.parse_json(first) catch {
              _ => Json::null()
            }
            match classify_jsonrpc_value(decoded) {
              Notification => {
                // First message is a notification (e.g., subscriptions/listen
                // ack or progress). Switch to SSE mode and stream until the
                // final response arrives.
                conn.send_response(200, "OK", extra_headers={
                  "Content-Type": "text/event-stream",
                  "X-Accel-Buffering": "no",
                  "Cache-Control": "no-cache",
                  "MCP-Protocol-Version": @types.ProtocolVersion,
                })
                // ServerConnection writes are buffered; without an explicit
                // flush nothing reaches the wire until end_response, which
                // for a long-lived subscriptions/listen stream never comes.
                conn.flush_partial_data()
                conn.text.write_string(sse_event_line(first))
                conn.flush_partial_data()
                @async.with_task_group(group => {
                  // Keepalive travels through the same queue: exactly one task owns socket writes.
                  // This detects disconnects without consuming pipelined HTTP request bytes.
                  group.spawn_bg(
                    () => {
                      while true {
                        @async.sleep(self.keepalive_interval_ms)
                        reply_queue.put(": keepalive\n\n")
                      }
                    },
                    no_wait=true,
                  )
                  while true {
                    let msg = reply_queue.get()
                    let is_keepalive = msg == ": keepalive\n\n"
                    conn.text.write_string(
                      if is_keepalive {
                        msg
                      } else {
                        sse_event_line(msg)
                      },
                    )
                    conn.flush_partial_data()
                    if !is_keepalive &&
                      classify_jsonrpc_message(msg) is FinalResponse {
                      break
                    }
                  }
                })
                conn.end_response()
              }
              _ => {
                // Single JSON response. MethodNotFound (-32601) maps to HTTP 404.
                let (status, reason) = http_response_status(decoded)
                conn.send_response(status, reason, extra_headers={
                  "Content-Type": "application/json",
                  "MCP-Protocol-Version": @types.ProtocolVersion,
                })
                conn.text.write_string(first)
                conn.end_response()
              }
            }
          }
          completed.val = true
        } catch {
          _ =>
            // A response may already be streaming. Never send a second status line after I/O failure.
            conn.close()
        }
      }
      _ => {
        // GET and DELETE (legacy session/SSE mechanisms) are gone;
        // any non-POST method on the MCP endpoint is rejected.
        conn.send_response(405, "Method Not Allowed")
        conn.end_response()
      }
    }
  }) catch {
    e => raise @types.WriteError("Server stopped: " + e.to_string())
  }
}

///|
/// Validate Streamable HTTP request metadata against the decoded JSON-RPC body.
///
/// Checked per spec basic/transports/streamable-http#server-validation:
/// - `MCP-Protocol-Version` present, equals the server's supported version,
///   and matches body `_meta.protocolVersion` when present.
/// - `Mcp-Method` present and matches body `method` for requests.
/// - `Mcp-Name` present for tools/call|resources/read|prompts/get requests
///   and matches body `params.name` (or `params.uri` for resources/read).
/// - `Mcp-Name` and recognized `Mcp-Param-*` values decode safely and match
///   their body values; annotated non-null parameters require headers.
/// - Requests (notifications excluded) carry the required `params._meta`
///   fields `io.modelcontextprotocol/protocolVersion` (string) and
///   `io.modelcontextprotocol/clientCapabilities` (object) per basic/index
///   #_meta.
///
/// Header/value failures return `HeaderMismatch` (-32020) except for an
/// unsupported protocol version, which returns `UnsupportedProtocolVersion`
/// (-32022). A missing or ill-typed required `_meta` field returns
/// `InvalidParams` (-32602). The caller maps these errors to HTTP 400.
fn HttpTransport::validate_request_headers(
  self : HttpTransport,
  req : @http.RequestHeader,
  json : Json,
  is_notif~ : Bool,
) -> Unit raise @types.MCPError {
  let body_method = if json is Object(obj) {
    match obj.get("method") {
      Some(String(m)) => m
      _ => ""
    }
  } else {
    ""
  }
  // Protocol version: header is mandatory and must be the version this
  // server implements. It must also match the body `_meta` value when both
  // are present.
  let body_pv = extract_meta_string(
    json, "io.modelcontextprotocol/protocolVersion",
  )
  guard req.headers.get("mcp-protocol-version") is Some(version) else {
    raise @types.HeaderMismatch("missing required MCP-Protocol-Version header")
  }
  if version != @types.ProtocolVersion {
    raise unsupported_protocol_version(version)
  }
  if body_pv is Some(bpv) && version != bpv {
    raise @types.HeaderMismatch(
      "MCP-Protocol-Version header '\{version}' does not match body '\{bpv}'",
    )
  }
  // Method header is required only for requests. Notification POSTs do not
  // carry method-header requirements in this revision of the spec.
  if !is_notif {
    guard req.headers.get("mcp-method") is Some(header_method) else {
      raise @types.HeaderMismatch("missing required Mcp-Method header")
    }
    if header_method != body_method {
      raise @types.HeaderMismatch(
        "Mcp-Method header '\{header_method}' does not match body method '\{body_method}'",
      )
    }
    let name_field = match body_method {
      "tools/call" | "prompts/get" => Some("name")
      "resources/read" => Some("uri")
      _ => None
    }
    if name_field is Some(field) {
      guard req.headers.get("mcp-name") is Some(name) else {
        raise @types.HeaderMismatch(
          "missing required Mcp-Name header for " + body_method,
        )
      }
      validate_name_header(name, extract_body_string(json, "params", field))
    }
  }
  if !is_notif && body_method == "tools/call" {
    match extract_body_string(json, "params", "name") {
      Some(name) =>
        match (self.tool_schema_resolver.val)(name) {
          Some(schema) => {
            let arguments = match json {
              Object(fields) =>
                match fields.get("params") {
                  Some(Object(params)) =>
                    params.get("arguments").unwrap_or(Json::object({}))
                  _ => Json::object({})
                }
              _ => Json::object({})
            }
            let headers : Array[(String, String)] = []
            for name, value in req.headers {
              headers.push((name.0, value))
            }
            match validate_tool_parameter_headers(schema, arguments, headers) {
              Ok(_) => ()
              Err(reason) => raise @types.HeaderMismatch(reason)
            }
          }
          None => ()
        }
      None => ()
    }
  }
  // Required body `_meta` fields (requests only; notifications carry no
  // mandatory `_meta` in this revision, so they are left unconstrained).
  // Headers are valid at this point; a request whose `_meta` is missing a
  // required field (or carries it with the wrong type) is malformed and
  // gets `Invalid params` (-32602), returned as HTTP 400 by the caller.
  // `body_pv` doubles as the protocolVersion presence check: it is `None`
  // when the field is absent or not a string.
  if !is_notif {
    if body_pv is None {
      raise @types.InvalidParams(
        "Missing required _meta field: io.modelcontextprotocol/protocolVersion",
      )
    }
    if !(extract_meta_field(json, "io.modelcontextprotocol/clientCapabilities")
      is Some(Object(_))) {
      raise @types.InvalidParams(
        "Missing required _meta field: io.modelcontextprotocol/clientCapabilities",
      )
    }
  }
}

///|
/// Validate an `Mcp-Name` header value: decode Base64 sentinels, reject
/// invalid characters in plain values, and compare with the body value.
fn validate_name_header(
  header_value : String,
  body_value : String?,
) -> Unit raise @types.MCPError {
  let expected = body_value.unwrap_or("")
  let decoded = match decode_mirrored_header(header_value) {
    Ok(value) => value
    Err(reason) => raise @types.HeaderMismatch("Mcp-Name: " + reason)
  }
  if decoded != expected {
    raise @types.HeaderMismatch("Mcp-Name header does not match body value")
  }
}

///|
/// Extract `_meta[key]` from a JSON-RPC message body.
fn extract_meta_field(body : Json, key : String) -> Json? {
  if body is Object(obj) {
    match obj.get("params") {
      Some(Object(params)) =>
        match params.get("_meta") {
          Some(Object(meta)) => meta.get(key)
          _ => None
        }
      _ => None
    }
  } else {
    None
  }
}

///|
/// Extract `_meta[key]` as a string from a JSON-RPC message body.
fn extract_meta_string(body : Json, key : String) -> String? {
  match extract_meta_field(body, key) {
    Some(String(s)) => Some(s)
    _ => None
  }
}

///|
/// Extract `body[parent][child]` as a string.
fn extract_body_string(body : Json, parent : String, child : String) -> String? {
  if body is Object(obj) {
    match obj.get(parent) {
      Some(Object(p)) =>
        match p.get(child) {
          Some(String(s)) => Some(s)
          _ => None
        }
      _ => None
    }
  } else {
    None
  }
}

///|
pub async fn HttpTransport::receive_decoded_request(
  self : HttpTransport,
) -> DecodedHttpRequest? raise @types.TransportError {
  Some(self.pending_requests.get()) catch {
    e => raise @types.ReadError(e.to_string())
  }
}

///|
/// Preserve the existing string-based authenticated transport API.
pub async fn HttpTransport::receive_authenticated_request(
  self : HttpTransport,
) -> AuthenticatedRequest? raise @types.TransportError {
  self.receive_decoded_request().map(fn(request) { request.envelope })
}

///|
/// Low-level compatibility adapter. Runtime consumers should retain the authenticated envelope.
pub async fn HttpTransport::receive_request(
  self : HttpTransport,
) -> (String, @async.Queue[String])? raise @types.TransportError {
  self
  .receive_authenticated_request()
  .map(fn(request) { (request.message, request.reply) })
}

///|
pub async fn HttpTransport::receive(
  self : HttpTransport,
) -> String? raise @types.TransportError {
  match self.receive_request() {
    Some((message, reply_queue)) => {
      match id_key_from_message(message) {
        Some(id_key) => self.pending_reply_queues.set(id_key, reply_queue)
        None => ()
      }
      Some(message)
    }
    None => None
  }
}

///|
pub async fn HttpTransport::send(
  self : HttpTransport,
  message : String,
) -> Unit raise @types.TransportError {
  let id_key = match id_key_from_message(message) {
    Some(id) => id
    None =>
      raise @types.InvalidState("Cannot route response without a JSON-RPC id")
  }
  match self.pending_reply_queues.get(id_key) {
    Some(q) => {
      self.pending_reply_queues.remove(id_key)
      q.put(message) catch {
        e => raise @types.WriteError(e.to_string())
      }
    }
    None =>
      raise @types.InvalidState(
        "No pending HTTP request for JSON-RPC id: " + id_key,
      )
  }
}

///|
/// Trait-required stub. Server→client notifications over HTTP flow through
/// `MCPServer`'s per-subscription reply handles (`subscriptions/listen`),
/// not through this transport; the legacy GET-SSE event queue is gone.
pub fn HttpTransport::send_notification(
  self : HttpTransport,
  _notification : @types.Notification,
) -> Unit {
  ignore(self)
}

///|
pub fn HttpTransport::close(self : HttpTransport) -> Unit {
  ignore(self)
}
