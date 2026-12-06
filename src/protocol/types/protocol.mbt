///|
pub(all) const ProtocolVersion : String = "2026-07-28"

///|
#derive(Debug)
pub(all) enum RequestId {
  Str(String)
  Int(Int32)
  Number(JsonInteger)
}

///|
pub impl Eq for RequestId with fn equal(s, o) {
  match (s, o) {
    (Int(a), Int(b)) => a == b
    (Str(a), Str(b)) => a == b
    (Number(a), Number(b)) => a == b
    (Int(a), Number(b)) | (Number(b), Int(a)) => b.as_int() == Some(a)
    _ => false
  }
}

///|
pub fn RequestId::key(s : Self) -> String {
  match s {
    Str(v) => "s:" + v
    Int(v) => "n:" + JsonInteger::from_int(v).canonical_key()
    Number(v) => "n:" + v.canonical_key()
  }
}

///|
pub fn RequestId::to_json_string(s : Self) -> String {
  match s {
    Int(v) => v.to_string()
    Number(v) => v.raw()
    Str(v) => Json::string(v).stringify()
  }
}

///|
pub fn RequestId::from_json(v : Json) -> Self raise Err {
  match v {
    String(s) => Str(s)
    Number(_, ..) => {
      let n = JsonInteger::from_json(v) catch {
        _ =>
          raise InvalidRequest("Request ID number must be an exact integer")
      }
      match n.as_int() {
        Some(i) => Int(i)
        None => Number(n)
      }
    }
    _ => raise InvalidRequest("Invalid request ID: must be string or integer")
  }
}

///|
pub impl ToJson for RequestId with fn to_json(s) {
  match s {
    Str(v) => js(v)
    Int(v) => Json::number(v.to_double())
    Number(v) => v.to_json()
  }
}

///|
#derive(Debug, Eq)
pub(all) struct JsonRpcRequest {
  id : RequestId
  method_name : String
  params : Json
}

///|
pub fn JsonRpcRequest::from_json(v : Json) -> Self raise Err {
  guard v is Object(f) else {
    raise InvalidRequest("Request must be a JSON object")
  }
  req_r(
    f.get("jsonrpc") == Some(js("2.0")),
    "Missing or invalid 'jsonrpc' version",
  )
  let id = match f.get("id") {
    Some(id) => RequestId::from_json(id)
    None => raise InvalidRequest("Missing 'id' field")
  }
  let method_name = match f.get("method") {
    Some(String(m)) => m
    _ => raise InvalidRequest("Missing or invalid 'method' field")
  }
  let params = match f.get("params") {
    Some(Object(p)) => jo(p)
    None => {}
    Some(_) =>
      raise InvalidRequest("Invalid 'params' field: must be an object")
  }
  { id, method_name, params, }
}

///|
#derive(Debug, Eq)
pub(all) struct ServerInfo {
  name : String
  title : String?
  version : String
  description : String?
}
