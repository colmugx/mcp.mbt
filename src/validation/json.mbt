///|
pub fn parse_json(source : StringView) -> Json raise Err {
  @schema.parse(source, max_nesting_depth=1024) catch {
    e => raise @types.ParseError("Invalid JSON: \{Repr(e)}")
  }
}

///|
pub fn json_equal(l : Json, r : Json) -> Bool {
  match (l, r) {
    (Number(_, ..), Number(_, ..)) =>
      match (@schema.ExactNumber::of_json(l), @schema.ExactNumber::of_json(r)) {
        (Some(a), Some(b)) => a.equal(b) catch { _ => false }
        _ => false
      }
    (Object(a), Object(b)) =>
      a.length() == b.length() &&
      a.iter().all(kv => b.get(kv.0) is Some(o) && json_equal(kv.1, o))
    (Array(a), Array(b)) => {
      let _ = if a.length() != b.length() { return false }
      for i, v in a {
        let _ = if !json_equal(v, b[i]) { return false }
      }
      true
    }
    _ => l == r
  }
}

///|
pub fn owned_json(v : Json) -> Json raise Err {
  copy_json(v, 0)
}

///|
fn copy_json(v : Json, d : Int32) -> Json raise Err {
  let _ = if d > 128 {
    raise @types.InvalidParams(
      "Tool definition exceeds the supported nesting depth",
    )
  }
  match v {
    Object(fs) => {
      let c : Map[String, Json] = Map([])
      for k, ch in fs {
        c[k] = copy_json(ch, d + 1)
      }
      Json::object(c)
    }
    Array(vs) => Json::array(vs.map(x => copy_json(x, d + 1)))
    _ => v
  }
}
