///|
pub using @types {type ToolResult}

///|
#derive(Eq, Debug)
pub(all) enum ToolCallOutcome {
  Complete(ToolResult)
  InputRequired(
    input_requests~ : Map[String, @types.InputRequestEntry],
    state~ : Json,
  )
}

///|
#derive(Eq, Debug)
pub(all) struct ParamDef {
  name : String
  description : String
  type_ : String
  required : Bool
}

///|
pub(open) trait Tool {
  fn name(Self) -> String
  fn description(Self) -> String
  fn params(Self) -> Array[ParamDef]
  async fn execute(Self, @runtime.RequestContext, Json) -> ToolCallOutcome
}

///|
pub fn get_string(j : Json, k : String) -> Result[String, ToolResult] {
  match get_optional_string(j, k) {
    Ok(Some(s)) => Ok(s)
    Ok(None) => Err(ToolResult::error("Missing required field '\{k}'"))
    Err(e) => Err(e)
  }
}

///|
pub fn get_number(j : Json, k : String) -> Result[Double, ToolResult] {
  match get_optional_number(j, k) {
    Ok(Some(n)) => Ok(n)
    Ok(None) => Err(ToolResult::error("Missing required field '\{k}'"))
    Err(e) => Err(e)
  }
}

///|
pub fn get_optional_string(j : Json, k : String) -> Result[String?, ToolResult] {
  guard j is Object(m) else {
    return Err(ToolResult::error("Expected JSON object"))
  }
  match m.get(k) {
    Some(String(s)) => Ok(Some(s))
    Some(Null) | None => Ok(None)
    Some(_) => Err(ToolResult::error("Field '\{k}' is not a string"))
  }
}

///|
pub fn get_optional_number(j : Json, k : String) -> Result[Double?, ToolResult] {
  guard j is Object(m) else {
    return Err(ToolResult::error("Expected JSON object"))
  }
  match m.get(k) {
    Some(Number(n, ..)) => Ok(Some(n))
    Some(Null) | None => Ok(None)
    Some(_) => Err(ToolResult::error("Field '\{k}' is not a number"))
  }
}
