///|
pub fn check_roots_request(v : Json) -> Unit raise Err {
  guard v is Object(f) &&
    (f.get("_meta") is None || f.get("_meta") is Some(Object(_))) else {
    raise @types.InvalidParams("Invalid roots/list request")
  }
}

///|
pub fn check_roots_response(v : Json) -> Unit raise Err {
  guard v is { "roots": Array(roots), .. } else {
    raise @types.InvalidParams("roots/list response requires a roots array")
  }
  for r in roots {
    guard r is Object(f) &&
      f.get("uri") is Some(String(u)) &&
      u.has_prefix("file://") &&
      (f.get("name") is None || f.get("name") is Some(String(_))) &&
      (f.get("_meta") is None || f.get("_meta") is Some(Object(_))) else {
      raise @types.InvalidParams("Invalid root entry")
    }
  }
}

///|
pub fn check_input_response(
  m : String,
  req : Json,
  resp : Json,
) -> Unit raise Err {
  match m {
    "elicitation/create" =>
      ElicitationValidator::compile(req).check_response(resp)
    "sampling/createMessage" => check_sampling_response(req, resp)
    "roots/list" => check_roots_response(resp)
    _ => raise @types.InvalidParams("Unknown input request method: " + m)
  }
}

///|
pub fn check_unbound_input_response(resp : Json) -> Unit raise Err {
  let el = Some(@types.ElicitationResult::from_json(resp)) catch {
    @types.InvalidParams(_) => None
    e => raise e
  }
  let _ = if el is Some(r) && (r.action == @types.Accept || r.content is None) {
    return
  }
  let ok = fn(f : () -> Unit raise Err) -> Bool raise Err {
    try {
      f()
      true
    } catch {
      @types.InvalidParams(_) => false
      e => raise e
    }
  }
  if !ok(() => check_roots_response(resp)) &&
    !ok(() => ignore(@types.CreateMessageResult::from_json(resp))) {
    raise @types.InvalidParams(
      "Value is not a supported InputResponse union member",
    )
  }
}
