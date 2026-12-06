///|
type MapJ = Map[String, Json]

///|
type ArrS = Array[String]

///|
type Err = MCPError

///|
fn js(s : String) -> Json {
  Json::string(s)
}

///|
fn jo(f : MapJ) -> Json {
  Json::object(f)
}

///|
fn req_p(ok : Bool, m : String) -> Unit raise Err {
  let _ = if !ok { raise InvalidParams(m) }
}

///|
fn[T] opt_p(v : T?, m : String) -> T raise Err {
  if v is Some(x) {
    x
  } else {
    raise InvalidParams(m)
  }
}

///|
fn[T] opt_r(v : T?, m : String) -> T raise Err {
  if v is Some(x) {
    x
  } else {
    raise InvalidRequest(m)
  }
}

///|
fn w_obj(v : Json) -> MapJ raise Err {
  guard v is Object(f) else { raise InvalidParams("Expected a JSON object") }
  f
}

///|
fn w_str(f : MapJ, k : String) -> String raise Err {
  guard f.get(k) is Some(String(v)) else {
    raise InvalidParams("Missing or invalid '\{k}' string field")
  }
  v
}

///|
fn w_ostr(f : MapJ, k : String) -> String? raise Err {
  match f.get(k) {
    None => None
    Some(String(v)) => Some(v)
    _ => raise InvalidParams("Invalid '\{k}' string field")
  }
}

///|
fn w_obool(f : MapJ, k : String) -> Bool? raise Err {
  match f.get(k) {
    None => None
    Some(True) => Some(true)
    Some(False) => Some(false)
    _ => raise InvalidParams("Invalid '\{k}' boolean field")
  }
}

///|
fn w_pbool(f : MapJ, k : String, v : Bool?) -> Unit {
  let _ = if v is Some(b) { f[k] = Json::boolean(b) }
}

///|
fn w_oobj(f : MapJ, k : String) -> MapJ? raise Err {
  match f.get(k) {
    None => None
    Some(Object(v)) => Some(v.copy())
    _ => raise InvalidParams("Invalid '\{k}' object field")
  }
}

///|
fn w_ostrs(f : MapJ, k : String) -> ArrS? raise Err {
  w_oarr(f, k, v => w_str({ "s": v }, "s"))
}

///|
fn[T] w_oarr(
  f : MapJ,
  k : String,
  dec : (Json) -> T raise Err,
) -> Array[T]? raise Err {
  match f.get(k) {
    None => None
    Some(Array(vs)) => Some(vs.map(dec))
    _ => raise InvalidParams("Invalid '\{k}' array field")
  }
}

///|
fn[T] w_arr(
  f : MapJ,
  k : String,
  dec : (Json) -> T raise Err,
) -> Array[T] raise Err {
  opt_p(w_oarr(f, k, dec), "Missing '\{k}' array")
}

///|
fn w_ext(f : MapJ, owned : ArrS) -> MapJ {
  let _ = if f.is_empty() { return Map([]) }
  let ext = f.copy()
  for k in owned {
    ext.remove(k)
  }
  ext
}

///|
fn w_pstr(f : MapJ, k : String, v : String?) -> Unit {
  let _ = if v is Some(s) { f[k] = Json::string(s) }
}

///|
fn ps2(f : MapJ, k1 : String, v1 : String?, k2 : String, v2 : String?) -> Unit {
  ignore((w_pstr(f, k1, v1), w_pstr(f, k2, v2)))
}

///|
fn p2(f : MapJ, k1 : String, v1 : Json, k2 : String, v2 : Json) -> Unit {
  ignore((f.set(k1, v1), f.set(k2, v2)))
}

///|
fn w_pmeta(f : MapJ, m : MapJ?) -> Unit {
  let _ = if m is Some(m) { f["_meta"] = Json::object(m.copy()) }
}

///|
fn[T : ToJson] w_put(f : MapJ, k : String, v : T?) -> Unit {
  let _ = if v is Some(x) { f[k] = x.to_json() }
}

///|
fn w_pjson(f : MapJ, k : String, v : Json?) -> Unit {
  let _ = if v is Some(x) { f[k] = x }
}

///|
fn w_int(f : MapJ, k : String) -> JsonInteger raise Err {
  let v = opt_p(f.get(k), "Missing '\{k}' integer")
  JsonInteger::from_json(v) catch {
    _ => raise InvalidParams("Invalid '\{k}' integer")
  }
}

///|
fn w_oint(f : MapJ, k : String) -> JsonInteger? raise Err {
  if f.contains(k) {
    Some(w_int(f, k))
  } else {
    None
  }
}

///|
fn w_num(f : MapJ, k : String) -> JsonNumber raise Err {
  let v = opt_p(f.get(k), "Missing '\{k}' finite number")
  JsonNumber::from_json(v) catch {
    _ => raise InvalidParams("Invalid '\{k}' finite number")
  }
}

///|
fn w_onum(f : MapJ, k : String) -> JsonNumber? raise Err {
  if f.contains(k) {
    Some(w_num(f, k))
  } else {
    None
  }
}

///|
fn exact_unit_range(k : String) -> Bool {
  decimal_key_compare(k, "0e0") >= 0 && decimal_key_compare(k, "1e0") <= 0
}

///|
pub extend TransportError with Show::{to_string}

///|
pub extend ContentBlock with ToJson::{to_json}

///|
pub extend Icon with ToJson::{to_json}

///|
pub extend PromptArgument with ToJson::{to_json}

///|
pub extend PromptMessage with ToJson::{to_json}

///|
pub extend ResourceContents with ToJson::{to_json}

///|
pub extend ResourceDefinition with ToJson::{to_json}

///|
pub extend SkillResource with ToJson::{to_json}

///|
pub extend ToolDefinition with ToJson::{to_json}
