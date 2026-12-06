///|
pub enum ClientBackend {
  Modern
  Legacy(@legacy.LegacyClient)
}

///|
priv enum ProbeVerdict {
  ModernError(Err)
  FallbackLegacy
  Fatal
}

///|
fn parse_jsonrpc_error(body : String) -> Err? {
  let j = @validation.parse_json(body) catch { _ => return None }
  guard j is { "error": Object(eo), .. } && eo.get("code") is Some(cv) else {
    return None
  }
  let code = JsonInteger::from_json(cv).as_int() catch { _ => None }
  guard code is Some(c) else { return None }
  let msg = if eo.get("message") is Some(String(s)) {
    s
  } else {
    "Unknown error"
  }
  let data = eo.get("data")
  match c {
    -32020 => Some(HeaderMismatch(msg))
    -32021 =>
      if data is Some({ "requiredCapabilities": rc, .. }) {
        Some(
          MissingRequiredClientCapability(msg, required=CCaps::from_json(rc)),
        ) catch {
          _ => None
        }
      } else {
        None
      }
    -32022 => {
      let mut supported : ArrS = []
      let mut requested = @types.ProtocolVersion
      if data is Some(Object(d)) {
        if d.get("supported") is Some(Array(a)) {
          supported = a.filter_map(x => {
            if x is String(s) {
              Some(s)
            } else {
              None
            }
          })
        }
        let _ = if d.get("requested") is Some(String(s)) { requested = s }
      }
      Some(UnsupportedProtocolVersion(msg, supported~, requested~))
    }
    _ => None
  }
}

///|
fn classify_probe_error(err : Err) -> ProbeVerdict {
  match err {
    HeaderMismatch(_)
    | MissingRequiredClientCapability(_, ..)
    | UnsupportedProtocolVersion(_, ..) => ModernError(err)
    TransportError(HttpError(c, b)) if c >= 400 && c < 500 =>
      if parse_jsonrpc_error(b) is Some(me) {
        ModernError(me)
      } else {
        FallbackLegacy
      }
    TransportError(Timeout) => FallbackLegacy
    TransportError(_) => Fatal
    _ => FallbackLegacy
  }
}

///|
fn build_legacy_meta(progress_token? : PTok) -> Json {
  let m : MapJ = Map([])
  let _ = if progress_token is Some(t) { m["progressToken"] = t.to_json() }
  Json::object(m)
}

///|
fn apply_legacy_meta_to_request(request : String, meta : Json) -> String {
  let j = @validation.parse_json(request) catch { _ => return request }
  if j is Object(o) && o.get("params") is Some(Object(p)) {
    let _ = if meta is Object(m) && !m.is_empty() {
      p["_meta"] = meta
    } else {
      p.remove("_meta")
    }
    o["params"] = Json::object(p)
    j.stringify()
  } else {
    request
  }
}

///|
fn transport_error_of(e : Error) -> @types.TransportError {
  match e {
    @types.ConnectionClosed => @types.ConnectionClosed
    @types.ReadError(m) => @types.ReadError(m)
    @types.WriteError(m) => @types.WriteError(m)
    @types.Timeout => @types.Timeout
    @types.InvalidState(m) => @types.InvalidState(m)
    @types.Unauthorized(m) => @types.Unauthorized(m)
    @types.Forbidden(m) => @types.Forbidden(m)
    @types.HttpError(c, b) => @types.HttpError(c, b)
    _ => @types.InvalidState(e.to_string())
  }
}

///|
async fn send_discover_probe(t : AnyT, meta : Json) -> SCaps {
  t.send(build_discover_request(1, meta)) catch {
    e =>
      if @async.is_being_cancelled() {
        raise e
      } else {
        raise Err::TransportError(transport_error_of(e))
      }
  }
  let resp = t.receive() catch {
    e =>
      if @async.is_being_cancelled() {
        raise e
      } else {
        raise Err::TransportError(transport_error_of(e))
      }
  }
  guard resp is Some(s) else {
    raise Err::TransportError(@types.ConnectionClosed)
  }
  let _ = if parse_jsonrpc_error(s) is Some(me) { raise me }
  parse_discover_capabilities(parse_jsonrpc_response(s))
}
