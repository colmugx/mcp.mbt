///|
pub struct LegacyHttpSessionTransport {
  base_url : String
  auth_token : String?
  closed : Bool
}

///|
fn[T] no_legacy_http() -> T {
  abort("LegacyHttpSessionTransport is not available on wasm-gc target")
}

///|
pub fn LegacyHttpSessionTransport::LegacyHttpSessionTransport(
  url~ : String,
  auth_token~ : String = "",
  extra_headers~ : Array[StrPair] = [],
) -> Self {
  ignore((url, auth_token, extra_headers))
  no_legacy_http()
}

///|
pub async fn LegacyHttpSessionTransport::send(
  s : Self,
  m : String,
) -> Unit raise TransportError {
  ignore((s, m))
  no_legacy_http()
}

///|
pub fn LegacyHttpSessionTransport::receive(s : Self) -> String? {
  ignore(s)
  no_legacy_http()
}

///|
pub async fn LegacyHttpSessionTransport::send_notification(
  s : Self,
  n : Notification,
) -> Unit raise TransportError {
  ignore((s, n))
  no_legacy_http()
}

///|
pub async fn LegacyHttpSessionTransport::close(s : Self) -> Unit {
  ignore(s)
  no_legacy_http()
}
