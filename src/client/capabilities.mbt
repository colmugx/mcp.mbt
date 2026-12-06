///|
pub fn MCPClient::with_capabilities(s : Self, c : CCaps) -> Self raise Err {
  let c = CCaps::from_json(c.to_json())
  let _ = if c.roots is Some(_) && s.roots_handler is None {
    raise InvalidParams("roots capability requires an on_roots handler")
  }
  let _ = if c.sampling is Some(_) && s.sampling_handler is None {
    raise InvalidParams("sampling capability requires an on_sampling handler")
  }
  let _ = if c.elicitation is Some(_) && s.elicitation_handler is None {
    raise InvalidParams(
      "elicitation capability requires an on_elicitation handler",
    )
  }
  s.with_caps(c)
}
