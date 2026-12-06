///|
fn sampling_tool_ids(
  m : @types.SamplingMessage,
) -> (Set[String], Set[String]) raise Err {
  let (uses, res) : (Set[String], Set[String]) = (Set([]), Set([]))
  let bs = match m.content {
    Single(b) => [b]
    Multiple(bs) => bs
  }
  for b in bs {
    match b {
      ToolUse(t) => {
        let _ = if m.role != @types.Assistant || uses.contains(t.id) {
          raise @types.InvalidParams(
            "Sampling tool uses require assistant role and distinct ids",
          )
        }
        uses.insert(t.id)
      }
      ToolResult(t) => {
        let _ = if m.role != @types.User || res.contains(t.tool_use_id) {
          raise @types.InvalidParams(
            "Sampling tool results require user role and distinct toolUseIds",
          )
        }
        res.insert(t.tool_use_id)
      }
      _ => ()
    }
  }
  let _ = if !res.is_empty() && res.length() != bs.length() {
    raise @types.InvalidParams(
      "Sampling tool-result messages must contain only tool results",
    )
  }
  (uses, res)
}

///|
pub fn check_sampling_request(
  req : Json,
) -> @types.CreateMessageRequest raise Err {
  let req = @types.CreateMessageRequest::from_json(req)
  let mut pending : Set[String] = Set([])
  for m in req.messages {
    let (uses, res) = sampling_tool_ids(m)
    let _ = if res.length() != pending.length() ||
      !res.iter().all(id => pending.contains(id)) {
      raise @types.InvalidParams(
        "Sampling tool uses must be immediately followed by exactly matching tool results",
      )
    }
    pending = uses
  }
  let _ = if !pending.is_empty() {
    raise @types.InvalidParams("Sampling history has unresolved tool uses")
  }
  req
}

///|
pub fn check_sampling_response(req : Json, resp : Json) -> Unit raise Err {
  let req = check_sampling_request(req)
  let resp = @types.CreateMessageResult::from_json(resp)
  let (uses, _) = sampling_tool_ids(
    @types.SamplingMessage::new(resp.role, resp.content),
  )
  let has = !uses.is_empty()
  match req.tool_choice {
    Some({ mode: Some(Required), .. }) if !has =>
      raise @types.InvalidParams(
        "Sampling toolChoice.required requires tool_use content",
      )
    Some({ mode: Some(Disabled), .. }) if has =>
      raise @types.InvalidParams(
        "Sampling toolChoice.none forbids tool_use content",
      )
    _ => ()
  }
}
