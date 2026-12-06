///|
fn client_capabilities_to_json(c : CCaps) -> Json {
  c.to_json()
}

///|
fn build_request_meta(
  name : String,
  version : String,
  caps : CCaps,
  log_level~ : String? = None,
) -> Json {
  let m : MapJ = {
    "io.modelcontextprotocol/protocolVersion": @types.ProtocolVersion,
    "io.modelcontextprotocol/clientCapabilities": client_capabilities_to_json(
      caps,
    ),
    "io.modelcontextprotocol/clientInfo": { "name": name, "version": version },
  }
  let _ = if log_level is Some(l) {
    m["io.modelcontextprotocol/logLevel"] = Json::string(l)
  }
  Json::object(m)
}

///|
fn build_list_req(id : Int32, m : String, meta : Json, cursor : String) -> Json {
  let p : MapJ = { "_meta": meta }
  let _ = if cursor != "" { p["cursor"] = Json::string(cursor) }
  { "jsonrpc": "2.0", "id": id, "method": m, "params": Json::object(p) }
}

///|
#warnings("-unused_value")
fn build_tools_list_request(
  id : Int32,
  meta : Json,
  cursor~ : String = "",
) -> String {
  build_list_req(id, "tools/list", meta, cursor).stringify()
}

///|
fn parse_argument_object(arguments : String) -> Json raise Err {
  let v = @validation.parse_json(arguments) catch {
    _ => raise InvalidParams("Arguments must be valid JSON")
  }
  guard v is Object(_) else {
    raise InvalidParams("Arguments must be a JSON object")
  }
  v
}

///|
fn build_tools_call_request_json(
  id : Int32,
  name : String,
  meta : Json,
  arguments~ : Json,
  progress_token? : PTok,
) -> Json raise Err {
  guard arguments is Object(_) else {
    raise InvalidParams("Arguments must be a JSON object")
  }
  let m = match (progress_token, meta) {
    (Some(tok), Object(o)) => {
      let (f, v) = (o.copy(), tok.to_json())
      ignore(PTok::from_json(v))
      f["progressToken"] = v
      Json::object(f)
    }
    _ => meta
  }
  {
    "jsonrpc": "2.0",
    "id": id,
    "method": "tools/call",
    "params": { "name": name, "arguments": arguments, "_meta": m },
  }
}

///|
#warnings("-unused_value")
fn build_tools_call_request(
  id : Int32,
  name : String,
  meta : Json,
  arguments~ : String = "{}",
  progress_token? : PTok,
) -> String raise Err {
  build_tools_call_request_json(
    id,
    name,
    meta,
    arguments=parse_argument_object(arguments),
    progress_token?,
  ).stringify()
}

///|
#warnings("-unused_value")
fn build_resources_list_request(
  id : Int32,
  meta : Json,
  cursor~ : String = "",
) -> String {
  build_list_req(id, "resources/list", meta, cursor).stringify()
}

///|
fn build_res_read_json(id : Int32, uri : String, meta : Json) -> Json {
  {
    "jsonrpc": "2.0",
    "id": id,
    "method": "resources/read",
    "params": { "uri": uri, "_meta": meta },
  }
}

///|
#warnings("-unused_value")
fn build_resources_read_request(
  id : Int32,
  uri : String,
  meta : Json,
) -> String {
  build_res_read_json(id, uri, meta).stringify()
}

///|
#warnings("-unused_value")
fn build_prompts_list_request(
  id : Int32,
  meta : Json,
  cursor~ : String = "",
) -> String {
  build_list_req(id, "prompts/list", meta, cursor).stringify()
}

///|
fn build_prompts_get_json(
  id : Int32,
  name : String,
  meta : Json,
  arguments~ : String = "{}",
) -> Json raise Err {
  let args = parse_argument_object(arguments)
  {
    "jsonrpc": "2.0",
    "id": id,
    "method": "prompts/get",
    "params": { "name": name, "arguments": args, "_meta": meta },
  }
}

///|
#warnings("-unused_value")
fn build_prompts_get_request(
  id : Int32,
  name : String,
  meta : Json,
  arguments~ : String = "{}",
) -> String raise Err {
  build_prompts_get_json(id, name, meta, arguments~).stringify()
}

///|
fn build_comp_json(
  id : Int32,
  meta : Json,
  r : CompRef,
  argument_name~ : String,
  argument_value~ : String,
  context_arguments? : StrMap,
) -> Json {
  let context = context_arguments.map(arguments => {
    CompletionContext::new(arguments~)
  })
  let p = CompleteRequestParams::new(
    r,
    CompletionArgument::new(argument_name, argument_value),
    context?,
  ).to_json()
  guard p is Object(f) else { abort("Completion params must be an object") }
  f["_meta"] = meta
  {
    "jsonrpc": "2.0",
    "id": id,
    "method": "completion/complete",
    "params": Json::object(f),
  }
}

///|
#warnings("-unused_value")
fn build_completion_reference_request(
  id : Int32,
  meta : Json,
  r : CompRef,
  argument_name~ : String,
  argument_value~ : String,
  context_arguments? : StrMap,
) -> String {
  build_comp_json(
    id,
    meta,
    r,
    argument_name~,
    argument_value~,
    context_arguments?,
  ).stringify()
}

///|
fn build_sub_json(id : Int32, meta : Json, filter : ListenFilter) -> Json {
  let n : MapJ = Map([])
  let _ = if filter.tools_list_changed { n["toolsListChanged"] = true }
  let _ = if filter.prompts_list_changed { n["promptsListChanged"] = true }
  let _ = if filter.resources_list_changed { n["resourcesListChanged"] = true }
  let _ = if filter.resource_subscriptions.length() > 0 {
    n["resourceSubscriptions"] = Json::array(
      filter.resource_subscriptions.map(Json::string),
    )
  }
  {
    "jsonrpc": "2.0",
    "id": id,
    "method": "subscriptions/listen",
    "params": { "notifications": Json::object(n), "_meta": meta },
  }
}

///|
#warnings("-unused_value")
fn build_subscriptions_listen_request(
  id : Int32,
  meta : Json,
  filter : ListenFilter,
) -> String {
  build_sub_json(id, meta, filter).stringify()
}

///|
fn build_discover_request(id : Int32, meta : Json) -> String {
  build_list_req(id, "server/discover", meta, "").stringify()
}

///|
fn validate_tool_header_schema(s : Json) -> HeaderSchemaValidation {
  @transport.validate_tool_header_schema(s)
}
