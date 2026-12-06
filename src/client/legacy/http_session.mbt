///|
pub struct LegacyHttpSessionTransport {
  base_url : String
  auth_token : String?
  mut session_id : String?
  mut closed : Bool
  pending_responses : @async.Queue[String]
  extra_headers : Array[StrPair]
}

///|
pub fn LegacyHttpSessionTransport::LegacyHttpSessionTransport(
  url~ : String,
  auth_token~ : String = "",
  extra_headers~ : Array[StrPair] = [],
) -> Self {
  {
    base_url: url,
    auth_token: if auth_token == "" {
      None
    } else {
      Some(auth_token)
    },
    session_id: None,
    closed: false,
    pending_responses: @async.Queue(kind=Unbounded),
    extra_headers,
  }
}

///|
fn LegacyHttpSessionTransport::apply_request_headers(
  s : Self,
  h : @http.Headers,
) -> Unit {
  h["Content-Type"] = "application/json"
  h["Accept"] = "application/json, text/event-stream"
  h["MCP-Protocol-Version"] = legacy_protocol_version
  let _ = if s.auth_token is Some(t) { h["Authorization"] = "Bearer " + t }
  let _ = if s.session_id is Some(sid) { h["Mcp-Session-Id"] = sid }
  for kv in s.extra_headers {
    h[kv.0] = kv.1
  }
}

///|
async fn LegacyHttpSessionTransport::do_post(
  s : Self,
  message : String,
) -> (@http.ResponseHeader, @http.ClientConnection) {
  if s.closed {
    raise TransportError::InvalidState("Cannot send on closed transport")
  }
  let headers : @http.Headers = Map([])
  s.apply_request_headers(headers)
  let c = @http.post_stream(s.base_url, headers~)
  errdefer c.close()
  c.write(@utf8.encode(message)) catch {
    e =>
      if @async.is_being_cancelled() {
        raise e
      } else {
        raise TransportError::WriteError("Failed to write body: \{Repr(e)}")
      }
  }
  c.flush_partial_data()
  let r = c.end_request()
  if r.code == 401 {
    let w = r.headers.get("www-authenticate").unwrap_or("")
    raise TransportError::Unauthorized(
      if w == "" {
        "HTTP 401 Unauthorized"
      } else {
        "HTTP 401 Unauthorized — WWW-Authenticate: " + w
      },
    )
  }
  if r.code == 403 {
    raise TransportError::Forbidden(
      "HTTP 403 Forbidden — insufficient permissions",
    )
  }
  if r.code >= 400 {
    let b = @utf8.decode(c.read_all()) catch { _ => "" }
    raise TransportError::HttpError(r.code, b)
  }
  if r.headers.get("Mcp-Session-Id") is Some(sid) {
    s.session_id = Some(sid)
  }
  (r, c)
}

///|
pub async fn LegacyHttpSessionTransport::send(
  s : Self,
  message : String,
) -> Unit {
  let (r, c) = s.do_post(message)
  defer c.close()
  let ct = r.headers
    .get("content-type")
    .map(x => x.to_lower())
    .unwrap_or("application/json")
  if ct.contains("text/event-stream") {
    let rdr = @transport.SseEventReader::new(c)
    while true {
      let (d, id) = rdr.next()
      match @transport.sse_event_verdict(d, id) {
        @transport.SseEventVerdict::Message(ej) =>
          s.pending_responses.put(ej) catch {
            _ => ()
          }
        @transport.SseEventVerdict::Skip => ()
        @transport.SseEventVerdict::Eof => break
      }
    }
  } else {
    let b = c.read_all() catch {
      e =>
        if @async.is_being_cancelled() {
          raise e
        } else {
          raise TransportError::ReadError(
            "Failed to read response body: \{Repr(e)}",
          )
        }
    }
    let bs = @utf8.decode(b) catch {
      e =>
        if @async.is_being_cancelled() {
          raise e
        } else {
          raise TransportError::ReadError(
            "Failed to decode response body: \{Repr(e)}",
          )
        }
    }
    s.pending_responses.put(bs) catch {
      _ => ()
    }
  }
}

///|
pub fn LegacyHttpSessionTransport::receive(s : Self) -> String? {
  if s.closed {
    None
  } else {
    s.pending_responses.try_get() catch {
      _ => None
    }
  }
}

///|
pub async fn LegacyHttpSessionTransport::send_notification(
  s : Self,
  n : Notification,
) -> Unit {
  let (_, c) = s.do_post(n.to_jsonrpc_string())
  c.close()
}

///|
pub async fn LegacyHttpSessionTransport::close(s : Self) -> Unit {
  let _ = if s.closed { return }
  if s.session_id is Some(sid) {
    let headers : @http.Headers = Map([])
    headers["Mcp-Session-Id"] = sid
    if s.auth_token is Some(t) {
      headers["Authorization"] = "Bearer " + t
    }
    for kv in s.extra_headers {
      headers[kv.0] = kv.1
    }
    ignore(@http.request_binary(@http.Delete, s.base_url, b"", headers~)) catch {
      _ => ()
    }
  }
  s.closed = true
  s.pending_responses.close(clear=true)
}
