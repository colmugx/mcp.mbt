///|
pub struct MCPHost {
  name : String
  version : String
  connections : Map[String, MCPClient]
}

///|
pub fn MCPHost::MCPHost(name~ : String, version~ : String) -> Self {
  { name, version, connections: Map([]), }
}

///|
pub async fn MCPHost::connect_http(
  s : Self,
  name~ : String,
  url~ : String,
  auth_token~ : String = "",
  era~ : ProtocolEra = Auto,
) -> Unit {
  s.connections[name] = MCPClient::connect_http(
    url~,
    name=s.name + "/" + name,
    version=s.version,
    auth_token~,
    era~,
  )
}

///|
pub async fn MCPHost::connect_stdio(
  s : Self,
  name~ : String,
  cmd~ : String,
  args~ : ArrS = [],
  extra_env~ : StrMap = {},
  group~ : TaskGroup,
  era~ : ProtocolEra = Auto,
) -> Unit {
  s.connections[name] = MCPClient::connect_stdio(
    cmd~,
    args~,
    name=s.name + "/" + name,
    version=s.version,
    extra_env~,
    group~,
    era~,
  )
}

///|
pub async fn MCPHost::list_tools(s : Self) -> ListToolsResult {
  let res : Map[String, ListToolsResult] = Map([])
  for n, c in s.connections {
    res[n] = c.list_tools()
  }
  aggregate_tool_lists(res)
}

///|
fn aggregate_tool_lists(
  results : Map[String, ListToolsResult],
) -> ListToolsResult {
  let (tools, sources) : (Array[TDef], MapJ) = ([], Map([]))
  for n, r in results {
    for t in r.tools {
      tools.push({ ..t, name: n + "." + t.name, })
    }
    let src : MapJ = { "metadata": r.metadata.to_json() }
    let _ = if r.next_cursor is Some(c) { src["nextCursor"] = Json::string(c) }
    sources[n] = Json::object(src)
  }
  let metadata = RMeta::empty()
  metadata.extensions["dev.moonbit.mcp/hostSources"] = Json::object(sources)
  { tools, next_cursor: None, metadata, }
}

///|
fn MCPHost::resolve_tool(
  s : Self,
  qn : String,
) -> (MCPClient, String) raise Err {
  guard qn.split_once(".") is Some((cv, tv)) else {
    raise InvalidRequest("Tool name must be qualified as '<connection>.<tool>'")
  }
  let cn = cv.to_owned()
  guard s.connections.get(cn) is Some(c) else {
    raise MethodNotFound("Connection not found: " + cn)
  }
  (c, tv.to_owned())
}

///|
pub async fn MCPHost::call_tool(
  s : Self,
  qualified_name : String,
  arguments~ : String = "{}",
) -> CallToolResult {
  let (c, tn) = s.resolve_tool(qualified_name)
  c.call_tool(tn, arguments~)
}

///|
pub async fn MCPHost::call_tool_json(
  s : Self,
  qualified_name : String,
  arguments~ : Json,
) -> CallToolResult {
  let (c, tn) = s.resolve_tool(qualified_name)
  c.call_tool_json(tn, arguments~)
}

///|
pub async fn MCPHost::close_all(s : Self) -> Unit {
  for _, c in s.connections {
    c.close()
  }
  s.connections.clear()
}
