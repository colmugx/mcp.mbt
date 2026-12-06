///|
type ST = StdioTransport

///|
type HT = HttpTransport

///|
pub struct StdioTransport {
  closed : Bool
}

///|
pub fn ST::StdioTransport() -> ST {
  { closed: false, }
}

///|
pub async fn ST::receive(_s : Self) -> String? raise TErr {
  abort("StdioTransport is not available on this target")
}

///|
pub async fn ST::send(_s : Self, _m : String) -> Unit raise TErr {
  abort("StdioTransport is not available on this target")
}

///|
pub async fn ST::send_notification(_s : Self, _n : Notif) -> Unit raise TErr {
  abort("StdioTransport is not available on this target")
}

///|
pub fn ST::close(_s : Self) -> Unit {
  abort("StdioTransport is not available on this target")
}

///|
pub struct HttpTransport {
  port : Int32
  endpoint_path : String
  auth : AuthConfig?
}

///|
pub fn HT::HttpTransport(
  port~ : Int32 = 4240,
  endpoint_path~ : String = "/mcp",
  keepalive_interval_ms~ : Int32 = 15000,
) -> HT {
  abort("HttpTransport is not available on this target")
}

///|
pub async fn HT::start(_s : Self) -> Unit raise TErr {
  abort("HttpTransport is not available on this target")
}

///|
pub async fn HT::receive(_s : Self) -> String? raise TErr {
  abort("HttpTransport is not available on this target")
}

///|
pub async fn HT::send(_s : Self, _m : String) -> Unit raise TErr {
  abort("HttpTransport is not available on this target")
}

///|
pub async fn HT::send_notification(_s : Self, _n : Notif) -> Unit raise TErr {
  abort("HttpTransport is not available on this target")
}

///|
pub fn HT::set_tool_schema_resolver(_s : Self, _r : (String) -> Json?) -> Unit {
  abort("HttpTransport is not available on this target")
}

///|
pub fn HT::with_auth(_s : Self, _a : AuthConfig) -> HT {
  abort("HttpTransport is not available on this target")
}

///|
pub async fn HT::receive_request(
  _s : Self,
) -> (String, @async.Queue[String])? raise TErr {
  abort("HttpTransport is not available on this target")
}

///|
pub async fn HT::receive_decoded_request(
  _s : Self,
) -> DecodedHttpRequest? raise TErr {
  abort("HttpTransport decoded HTTP requests are unavailable on this target")
}

///|
pub async fn HT::receive_authenticated_request(
  _s : Self,
) -> AuthenticatedRequest? raise TErr {
  abort("HttpTransport is not available on this target")
}

///|
pub fn HT::close(_s : Self) -> Unit {
  ()
}
