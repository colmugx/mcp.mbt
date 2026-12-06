///|
let legacy_protocol_version : String = "2025-11-25"

///|
pub struct LegacyClient {
  client_name : String
  client_version : String
  transport : LegacyTransport
  request_mutex : @async.Mutex
  mut next_id : Int32
  mut server_name : String
  mut server_version : String
}

///|
fn LegacyClient::mk(
  client_name : String,
  client_version : String,
  transport : LegacyTransport,
) -> Self {
  {
    client_name,
    client_version,
    transport,
    request_mutex: @async.Mutex::Mutex(),
    next_id: 0,
    server_name: "unknown",
    server_version: "unknown",
  }
}

///|
pub fn LegacyClient::LegacyClient(
  name~ : String,
  version~ : String,
  transport~ : @transport.AnyTransport,
) -> Self {
  LegacyClient::mk(name, version, Wrapped(transport))
}

///|
fn LegacyClient::next_request_id(s : Self) -> Int32 {
  s.next_id += 1
  s.next_id
}

///|
fn parse_initialize_response(response : String) -> ServerInfo raise MCPError {
  let j = @json.parse(response) catch {
    _ => raise ParseError("Invalid initialize response")
  }
  guard j is Object(o) else {
    raise ParseError("initialize response is not an object")
  }
  guard o.get("result") is Some(Object(r)) else {
    raise InvalidRequest("initialize response missing result")
  }
  let (name, version) = if r.get("serverInfo") is Some(Object(i)) {
    let g = (k : String) => {
      if i.get(k) is Some(String(s)) {
        s
      } else {
        "unknown"
      }
    }
    (g("name"), g("version"))
  } else {
    ("unknown", "unknown")
  }
  { name, title: None, version, description: None, }
}

///|
pub async fn LegacyClient::initialize(s : Self) -> ServerInfo {
  let id = s.next_request_id()
  let req = Json::object({
    "jsonrpc": "2.0",
    "id": id,
    "method": "initialize",
    "params": {
      "protocolVersion": legacy_protocol_version,
      "capabilities": {},
      "clientInfo": { "name": s.client_name, "version": s.client_version },
    },
  }).stringify()
  let info = parse_initialize_response(s.send_raw(req))
  s.server_name = info.name
  s.server_version = info.version
  s.transport.send_notification({
    method_name: "notifications/initialized",
    params: None,
  }) catch {
    _ => ()
  }
  info
}

///|
pub async fn LegacyClient::send_raw(s : Self, request : String) -> String {
  s.request_mutex.acquire()
  defer s.request_mutex.release()
  s.transport.send(request) catch {
    e => raise MCPError::InternalError("Send failed: " + e.to_string())
  }
  let resp = s.transport.receive() catch {
    e => raise MCPError::InternalError("Receive failed: " + e.to_string())
  }
  guard resp is Some(rs) else {
    raise MCPError::InternalError("Connection closed")
  }
  rs
}

///|
fn build_ping_request(id : Int32) -> String {
  Json::object({ "jsonrpc": "2.0", "id": id, "method": "ping" }).stringify()
}

///|
pub async fn LegacyClient::ping(s : Self) -> Unit {
  let body = s.send_raw(build_ping_request(s.next_request_id()))
  let j = @json.parse(body) catch {
    _ => raise MCPError::ParseError("Invalid ping response")
  }
  guard j is Object(o) else {
    raise MCPError::ParseError("Ping response is not an object")
  }
  if o.get("error") is Some(Object(err)) {
    let m = if err.get("message") is Some(String(s)) {
      s
    } else {
      "ping failed"
    }
    raise MCPError::InternalError(m)
  }
}

///|
#warnings("-cancellable_defer")
pub async fn LegacyClient::connect_http(
  url~ : String,
  name~ : String,
  version~ : String,
  auth_token~ : String = "",
  extra_headers~ : Array[StrPair] = [],
) -> Self {
  let ht = LegacyHttpSessionTransport::LegacyHttpSessionTransport(
    url~,
    auth_token~,
    extra_headers~,
  )
  let c = LegacyClient::mk(name, version, HttpSession(ht))
  errdefer @async.protect_from_cancel(() => ht.close())
  ignore(c.initialize())
  c
}

///|
pub async fn LegacyClient::close(s : Self) -> Unit {
  s.transport.close()
}
