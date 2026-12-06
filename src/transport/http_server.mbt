///|
type HT = HttpTransport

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
pub fn HT::HttpTransport(
  port~ : Int32 = 4240,
  endpoint_path~ : String = "/mcp",
  keepalive_interval_ms~ : Int32 = 15000,
) -> HT {
  guard keepalive_interval_ms > 0 else {
    abort("SSE keepalive interval must be positive")
  }
  {
    port,
    endpoint_path,
    auth: None,
    keepalive_interval_ms,
    tool_schema_resolver: Ref((_ : String) => (None : Json?)),
    pending_requests: @async.Queue(kind=Unbounded),
    pending_reply_queues: Map([]),
  }
}

///|
pub fn HT::set_tool_schema_resolver(s : Self, r : (String) -> Json?) -> Unit {
  s.tool_schema_resolver.val = r
}

///|
fn id_key_from_message(message : String) -> String? {
  let j = @validation.parse_json(message) catch { _ => return None }
  guard j is { "id": id, .. } else { return None }
  Some(@types.RequestId::from_json(id).key()) catch {
    _ => None
  }
}

///|
pub fn HT::with_auth(s : Self, auth : AuthConfig) -> HT {
  { ..s, auth: Some(auth), }
}

///|
pub async fn HT::start(s : Self) -> Unit raise TErr {
  let addr = "127.0.0.1:" + s.port.to_string()
  let srv = @http.Server(@socket.Addr::parse(addr), reuse_addr=true) catch {
    e => raise @types.WriteError("Failed to create server: " + e.to_string())
  }
  srv.run_forever(async fn(req, conn) {
    let send_resp = async fn(
      code : Int32,
      rsn : String,
      body : String,
      extra_headers : Map[@http.CaseInsensitiveString, String],
    ) {
      conn.send_response(code, rsn, extra_headers~)
      let _ = if body != "" { conn.text.write_string(body) }
      conn.end_response()
    }
    if req.path == "/.well-known/oauth-protected-resource" {
      match s.auth {
        Some(a) => {
          let res = "http://127.0.0.1:" + s.port.to_string() + s.endpoint_path
          let srvs = a.authorization_servers
            .map(x => "\"" + x + "\"")
            .join(", ")
          send_resp(
            200,
            "OK",
            "{\"resource\":\"" +
            res +
            "\",\"authorization_servers\":[" +
            srvs +
            "]}",
            {
              "Content-Type": "application/json",
              "Cache-Control": "max-age=3600",
            },
          )
        }
        None => send_resp(404, "Not Found", "", {})
      }
      return
    }
    if req.path != s.endpoint_path {
      return send_resp(404, "Not Found", "", {})
    }
    let allowed_origins = s.auth.bind(a => a.allowed_origins)
    if req.headers.get("origin") is Some(orig) &&
      !origin_allowed(orig, allowed_origins) {
      return send_resp(403, "Forbidden", "{\"error\":\"invalid_origin\"}", {
        "Content-Type": "application/json",
      })
    }
    let principal = match s.auth {
      Some(a) => {
        let ah = req.headers.get("authorization").unwrap_or("")
        let base_www = "Bearer resource_metadata=\"" +
          a.resource_metadata_url +
          "\""
        if !ah.has_prefix("Bearer ") {
          let www = match a.required_scopes {
            Some(sc) => base_www + ", scope=\"" + sc + "\""
            None => base_www
          }
          return send_resp(401, "Unauthorized", "", { "WWW-Authenticate": www })
        }
        let authed = (a.authenticate)(ah[7:].trim().to_owned())
        if authed is None {
          return send_resp(401, "Unauthorized", "", {
            "WWW-Authenticate": base_www + ", error=\"invalid_token\"",
          })
        }
        authed
      }
      None => None
    }
    match req.meth {
      Post => {
        let send_400 = async fn(b : String) {
          send_resp(400, "Bad Request", b, {
            "Content-Type": "application/json",
          })
        }
        let message = @utf8.decode(conn.read_all()) catch {
          _ => return send_resp(400, "Bad Request", "", {})
        }
        let parsed = @validation.parse_json(message) catch {
          e => return send_400(jsonrpc_error_body(e, id=None))
        }
        guard parsed is Object(env) &&
          env.get("jsonrpc") == Some(Json::string("2.0")) &&
          env.get("method") is Some(String(_)) &&
          !env.contains("result") &&
          !env.contains("error") else {
          return send_400(
            jsonrpc_error_body(
              @types.InvalidRequest(
                "HTTP POST body must be a single JSON-RPC request or notification",
              ),
              id=request_id_from_json(parsed),
            ),
          )
        }
        let is_notif = is_notification(parsed)
        s.validate_request_headers(req, parsed, is_notif~) catch {
          e =>
            return send_400(
              jsonrpc_error_body(e, id=request_id_from_json(parsed)),
            )
        }
        let reply = @async.Queue(kind=Blocking(1))
        let cancellation_token = @runtime.CancellationToken::new()
        let done = Ref(false)
        defer {
          let _ = if !done.val { cancellation_token.cancel() }
          reply.close(clear=true)
        }
        try {
          s.pending_requests.put({
            envelope: { message, reply, principal, cancellation_token, },
            parsed,
          })
          if is_notif {
            send_resp(202, "Accepted", "", {
              "MCP-Protocol-Version": @types.ProtocolVersion,
            })
          } else {
            let first = reply.get()
            let json_hdrs : Map[@http.CaseInsensitiveString, String] = {
              "Content-Type": "application/json",
              "MCP-Protocol-Version": @types.ProtocolVersion,
            }
            if first.has_prefix("{\"jsonrpc\":\"2.0\",\"id\":") &&
              !first.contains("\"error\":") {
              send_resp(200, "OK", first, json_hdrs)
            } else {
              let dec = @validation.parse_json(first) catch {
                _ => Json::null()
              }
              match classify_jsonrpc_value(dec) {
                Notification => {
                  conn.send_response(200, "OK", extra_headers={
                    "Content-Type": "text/event-stream",
                    "X-Accel-Buffering": "no",
                    "Cache-Control": "no-cache",
                    "MCP-Protocol-Version": @types.ProtocolVersion,
                  })
                  conn.flush_partial_data()
                  conn.text.write_string(sse_event_line(first))
                  conn.flush_partial_data()
                  @async.with_task_group(group => {
                    group.spawn_bg(
                      () => {
                        while true {
                          @async.sleep(s.keepalive_interval_ms)
                          reply.put(": keepalive\n\n")
                        }
                      },
                      no_wait=true,
                    )
                    while true {
                      let msg = reply.get()
                      let ka = msg == ": keepalive\n\n"
                      conn.text.write_string(
                        if ka {
                          msg
                        } else {
                          sse_event_line(msg)
                        },
                      )
                      conn.flush_partial_data()
                      let _ = if !ka &&
                        classify_jsonrpc_message(msg) is FinalResponse {
                        break
                      }
                    }
                  })
                  conn.end_response()
                }
                _ => {
                  let (st, rsn) = http_response_status(dec)
                  send_resp(st, rsn, first, json_hdrs)
                }
              }
            }
          }
          done.val = true
        } catch {
          _ => conn.close()
        }
      }
      _ => send_resp(405, "Method Not Allowed", "", {})
    }
  }) catch {
    e => raise @types.WriteError("Server stopped: " + e.to_string())
  }
}

///|
fn HT::validate_request_headers(
  s : Self,
  req : @http.RequestHeader,
  j : Json,
  is_notif~ : Bool,
) -> Unit raise Err {
  let bm = if j is { "method": String(m), .. } { m } else { "" }
  let meta_f = (k : String) => {
    if j is { "params": { "_meta": Object(m), .. }, .. } {
      m.get(k)
    } else {
      None
    }
  }
  let body_s = (ch : String) => {
    if j is { "params": Object(po), .. } && po.get(ch) is Some(String(v)) {
      Some(v)
    } else {
      None
    }
  }
  let bpv = if meta_f("io.modelcontextprotocol/protocolVersion")
    is Some(String(v)) {
    Some(v)
  } else {
    None
  }
  guard req.headers.get("mcp-protocol-version") is Some(ver) else {
    raise @types.HeaderMismatch("missing required MCP-Protocol-Version header")
  }
  let _ = if ver != @types.ProtocolVersion {
    raise unsupported_protocol_version(ver)
  }
  let _ = if bpv is Some(b) && ver != b {
    raise @types.HeaderMismatch(
      "MCP-Protocol-Version header '\{ver}' does not match body '\{b}'",
    )
  }
  if !is_notif {
    guard req.headers.get("mcp-method") is Some(hm) else {
      raise @types.HeaderMismatch("missing required Mcp-Method header")
    }
    let _ = if hm != bm {
      raise @types.HeaderMismatch(
        "Mcp-Method header '\{hm}' does not match body method '\{bm}'",
      )
    }
    let nf = match bm {
      "tools/call" | "prompts/get" => Some("name")
      "resources/read" => Some("uri")
      _ => None
    }
    if nf is Some(f) {
      guard req.headers.get("mcp-name") is Some(n) else {
        raise @types.HeaderMismatch(
          "missing required Mcp-Name header for " + bm,
        )
      }
      let dec = match decode_mirrored_header(n) {
        Ok(v) => v
        Err(r) => raise @types.HeaderMismatch("Mcp-Name: " + r)
      }
      let _ = if dec != body_s(f).unwrap_or("") {
        raise @types.HeaderMismatch("Mcp-Name header does not match body value")
      }
    }
    if bm == "tools/call" &&
      body_s("name") is Some(tn) &&
      (s.tool_schema_resolver.val)(tn) is Some(sc) {
      let args = if j is { "params": { "arguments": a, .. }, .. } {
        a
      } else {
        {}
      }
      let hs : Array[(String, String)] = []
      for n, v in req.headers {
        hs.push((n.0, v))
      }
      let _ = if validate_tool_parameter_headers(sc, args, hs) is Err(r) {
        raise @types.HeaderMismatch(r)
      }
    }
    let _ = if bpv is None {
      raise @types.InvalidParams(
        "Missing required _meta field: io.modelcontextprotocol/protocolVersion",
      )
    }
    if !(meta_f("io.modelcontextprotocol/clientCapabilities") is Some(Object(_))) {
      raise @types.InvalidParams(
        "Missing required _meta field: io.modelcontextprotocol/clientCapabilities",
      )
    }
  }
}

///|
pub async fn HT::receive_decoded_request(
  s : Self,
) -> DecodedHttpRequest? raise TErr {
  Some(s.pending_requests.get()) catch {
    e => raise @types.ReadError(e.to_string())
  }
}

///|
pub async fn HT::receive_authenticated_request(
  s : Self,
) -> AuthenticatedRequest? raise TErr {
  s.receive_decoded_request().map(r => r.envelope)
}

///|
pub async fn HT::receive_request(
  s : Self,
) -> (String, @async.Queue[String])? raise TErr {
  s.receive_authenticated_request().map(r => (r.message, r.reply))
}

///|
pub async fn HT::receive(s : Self) -> String? raise TErr {
  match s.receive_request() {
    Some((msg, q)) => {
      let _ = if id_key_from_message(msg) is Some(k) {
        s.pending_reply_queues[k] = q
      }
      Some(msg)
    }
    None => None
  }
}

///|
pub async fn HT::send(s : Self, message : String) -> Unit raise TErr {
  guard id_key_from_message(message) is Some(k) else {
    raise @types.InvalidState("Cannot route response without a JSON-RPC id")
  }
  guard s.pending_reply_queues.get(k) is Some(q) else {
    raise @types.InvalidState("No pending HTTP request for JSON-RPC id: " + k)
  }
  s.pending_reply_queues.remove(k)
  q.put(message) catch {
    e => raise @types.WriteError(e.to_string())
  }
}

///|
pub fn HT::send_notification(_s : Self, _n : Notif) -> Unit {
  ()
}

///|
pub fn HT::close(_s : Self) -> Unit {
  ()
}
