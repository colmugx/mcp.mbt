///|
fn sealed_input_state(state : Json, requests : InReqs) -> Json {
  let inp : MapJ = Map([])
  for k, e in requests {
    inp[k] = { "method": e.method_name.to_method(), "params": e.params }
  }
  {
    "mrtrVersion": 1,
    "continuation": state,
    "inputRequests": Json::object(inp),
  }
}

///|
fn restore_input_state(state : Json, responses : MapJ) -> Json raise Err {
  guard state
    is {
      "mrtrVersion": Number(1, ..),
      "continuation": cont,
      "inputRequests": Object(reqs),
      ..
    } else {
    raise @types.InvalidParams("Unsupported MRTR continuation envelope")
  }
  let _ = if reqs.length() != responses.length() {
    raise @types.InvalidParams(
      "inputResponses must match the requested input keys",
    )
  }
  for k, req in reqs {
    guard responses.get(k) is Some(resp) else {
      raise @types.InvalidParams("Missing input response: " + k)
    }
    guard req is { "method": String(m), "params": p, .. } else {
      raise @types.InternalError("Malformed authenticated input request")
    }
    @validation.check_input_response(m, p, resp)
  }
  cont
}
