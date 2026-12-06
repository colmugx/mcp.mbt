///|
using @types {
  type MCPError,
  type ServerInfo,
  type Notification,
  type TransportError,
}

///|
type StrPair = (String, String)

///|
pub enum LegacyTransport {
  Wrapped(@transport.AnyTransport)
  HttpSession(LegacyHttpSessionTransport)
}

///|
async fn LegacyTransport::send(s : Self, m : String) -> Unit {
  match s {
    Wrapped(t) => t.send(m)
    HttpSession(t) => t.send(m)
  }
}

///|
async fn LegacyTransport::receive(s : Self) -> String? {
  match s {
    Wrapped(t) => t.receive()
    HttpSession(t) => t.receive()
  }
}

///|
async fn LegacyTransport::send_notification(s : Self, n : Notification) -> Unit {
  match s {
    Wrapped(t) => t.send_notification(n)
    HttpSession(t) => t.send_notification(n)
  }
}

///|
async fn LegacyTransport::close(s : Self) -> Unit {
  match s {
    Wrapped(t) => t.close()
    HttpSession(t) => t.close()
  }
}
