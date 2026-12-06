///|
fn expand_params_to_json(params : Array[@tool.ParamDef]) -> Json {
  let ps : Map[String, Json] = Map([])
  let req : Array[Json] = []
  for p in params {
    let m : Map[String, Json] = { "type": Json::string(p.type_) }
    if !p.description.is_empty() {
      m["description"] = Json::string(p.description)
    }
    ps[p.name] = Json::object(m)
    let _ = if p.required { req.push(Json::string(p.name)) }
  }
  {
    "type": "object",
    "properties": Json::object(ps),
    "required": Json::array(req),
  }
}

///|
fn[T : @tool.Tool] ToolRegistry::register_trait_tool(
  s : ToolRegistry,
  t : T,
) -> Unit raise @types.MCPError {
  s.register(t.name(), t.description(), expand_params_to_json(t.params()), (
    c,
    a,
  ) => Ok(t.execute(c, a)))
}
