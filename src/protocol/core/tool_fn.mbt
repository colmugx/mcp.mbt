///|
type TRes = @tool.ToolResult

///|
type RCtx = @runtime.RequestContext

///|
pub trait ToToolResult {
  fn to_tool_result(Self) -> TRes
}

///|
pub impl ToToolResult for String with fn to_tool_result(s) {
  TRes::text(s)
}

///|
pub impl ToToolResult for Int32 with fn to_tool_result(s) {
  TRes::text(s.to_string())
}

///|
pub impl ToToolResult for Bool with fn to_tool_result(s) {
  TRes::text(s.to_string())
}

///|
pub impl ToToolResult for Double with fn to_tool_result(s) {
  TRes::text(s.to_string())
}

///|
pub impl ToToolResult for TRes with fn to_tool_result(s) {
  s
}

///|
pub impl ToToolResult for Unit with fn to_tool_result(_) {
  TRes::text("ok")
}

///|
pub(all) struct ToolWrapper {
  name_impl : () -> String
  description_impl : () -> String
  params_impl : () -> Array[@tool.ParamDef]
  execute_impl : (RCtx, Json) -> TRes
}

///|
pub impl @tool.Tool for ToolWrapper with fn name(s) {
  (s.name_impl)()
}

///|
pub impl @tool.Tool for ToolWrapper with fn description(s) {
  (s.description_impl)()
}

///|
pub impl @tool.Tool for ToolWrapper with fn params(s) {
  (s.params_impl)()
}

///|
pub impl @tool.Tool for ToolWrapper with fn execute(s, c, j) {
  @tool.ToolCallOutcome::Complete((s.execute_impl)(c, j))
}

///|
pub fn[Args : Params, Ret : ToToolResult] tool_fn(
  handler : (RCtx, Args) -> Ret,
  name~ : String,
  description~ : String,
) -> ToolWrapper {
  let s = Args::schema()
  let params_impl = () => {
    let out : Array[@tool.ParamDef] = []
    if s.properties is Some(ps) {
      let req = s.required.unwrap_or([])
      for k, p in ps {
        out.push({
          name: k,
          description: p.description,
          type_: p.type_name,
          required: req.contains(k),
        })
      }
    }
    out
  }
  let execute_impl = (c, j) => {
    handler(c, Args::from_json(j)).to_tool_result() catch {
      ToolError(m) => TRes::error("Parameter error: " + m)
    }
  }
  {
    name_impl: () => name,
    description_impl: () => description,
    params_impl,
    execute_impl,
  }
}

///|
pub fn simple_tool(
  name : String,
  description : String,
  handler : (RCtx, Json) -> TRes,
) -> ToolWrapper {
  {
    name_impl: () => name,
    description_impl: () => description,
    params_impl: () => [],
    execute_impl: handler,
  }
}

///|
pub extend ToolWrapper with @colmugx/mcp/protocol/tool.Tool::{
  name,
  execute,
  params,
  description,
}
