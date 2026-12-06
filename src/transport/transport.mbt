///|
type Err = @types.MCPError

///|
type TErr = @types.TransportError

///|
type Notif = @types.Notification

///|
pub(open) trait Transport {
  fn receive(Self) -> String? raise TErr
  fn send(Self, String) -> Unit raise TErr
  fn send_notification(Self, Notif) -> Unit raise TErr
  fn close(Self) -> Unit
}

///|
pub(all) enum AnyTransport {
  Stdio(StdioTransport)
  StdioClient(StdioClientTransport)
  Http(HttpTransport)
  HttpClient(HttpClientTransport)
}

///|
pub async fn AnyTransport::receive(self : Self) -> String? {
  match self {
    Stdio(t) => t.receive()
    StdioClient(t) => t.receive()
    Http(t) => t.receive()
    HttpClient(t) => t.receive()
  }
}

///|
pub async fn AnyTransport::receive_decoded(self : Self) -> (String, Json)? {
  match self {
    HttpClient(t) => t.receive_decoded()
    _ =>
      self.receive().map(raw => {
        (raw, @validation.parse_json(raw) catch { _ => Json::null() })
      })
  }
}

///|
pub async fn AnyTransport::send(self : Self, message : String) -> Unit {
  match self {
    Stdio(t) => t.send(message)
    StdioClient(t) => t.send(message)
    Http(t) => t.send(message)
    HttpClient(t) => t.send(message)
  }
}

///|
pub async fn AnyTransport::send_json(self : Self, message : Json) -> Unit {
  match self {
    Stdio(t) => t.send(message.stringify())
    StdioClient(t) => t.send_json(message)
    Http(t) => t.send(message.stringify())
    HttpClient(t) => t.send_json(message)
  }
}

///|
pub async fn AnyTransport::send_notification(self : Self, n : Notif) -> Unit {
  match self {
    Stdio(t) => t.send_notification(n)
    StdioClient(t) => t.send_notification(n)
    Http(t) => t.send_notification(n)
    HttpClient(t) => t.send_notification(n)
  }
}

///|
pub fn AnyTransport::close(self : Self) -> Unit {
  match self {
    Stdio(t) => t.close()
    StdioClient(t) => t.close()
    Http(t) => t.close()
    HttpClient(t) => t.close()
  }
}

///|
fn validate_jsonrpc_value(json : Json) -> Unit raise Err {
  guard json is Object(o) else {
    raise @types.InvalidRequest("JSON-RPC message must be an object")
  }
  guard o.get("jsonrpc") is Some(String("2.0")) else {
    raise @types.InvalidRequest("Missing or invalid 'jsonrpc' field")
  }
  if !(o.contains("method") || o.contains("result") || o.contains("error")) {
    raise @types.InvalidRequest(
      "Must have 'method', 'result', or 'error' field",
    )
  }
}

///|
pub fn validate_jsonrpc_message(message : String) -> Unit raise Err {
  let json = @json.parse(message) catch {
    _ => raise @types.ParseError("Invalid JSON")
  }
  validate_jsonrpc_value(json)
}
