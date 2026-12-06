///|
fn server_info_meta(s : S) -> Json {
  let info : MapJ = {
    "name": Json::string(s.name),
    "version": Json::string(s.version),
  }
  let _ = if s.title is Some(t) { info["title"] = Json::string(t) }
  let _ = if s.description is Some(d) { info["description"] = Json::string(d) }
  Json::object(info)
}

///|
fn with_server_meta(s : S, result : Json) -> Json {
  guard result is Object(o) else { return result }
  let f = o.copy()
  let m = match o.get("_meta") {
    Some(Object(m)) => m.copy()
    _ => Map([])
  }
  m["io.modelcontextprotocol/serverInfo"] = server_info_meta(s)
  f["resultType"] = "complete"
  f["_meta"] = Json::object(m)
  Json::object(f)
}

///|
fn jsonrpc_input_required_str(
  s : S,
  id : RId,
  input_requests : InReqs,
  request_state~ : String? = None,
) -> String {
  let reqs : MapJ = Map([])
  for k, e in input_requests {
    reqs[k] = { "method": e.method_name.to_method(), "params": e.params }
  }
  let res : MapJ = {
    "resultType": "input_required",
    "inputRequests": Json::object(reqs),
    "_meta": { "io.modelcontextprotocol/serverInfo": server_info_meta(s) },
  }
  let _ = if request_state is Some(rs) {
    res["requestState"] = Json::string(rs)
  }
  Json::object({
    "jsonrpc": "2.0",
    "id": id.to_json(),
    "result": Json::object(res),
  }).stringify()
}

///|
fn jsonrpc_success_str(s : S, id : RId, result : Json) -> String {
  ignore(ResultMetadata::from_json(result, body_fields=[])) catch {
    _ =>
      return jsonrpc_error_str(
        id, -32603, "Handler returned invalid result metadata",
      )
  }
  Json::object({
    "jsonrpc": "2.0",
    "id": id.to_json(),
    "result": with_server_meta(s, result),
  }).stringify()
}

///|
fn jsonrpc_cacheable_success_str(
  s : S,
  id : RId,
  result : Json,
  ttl_ms : Int32,
  cache_scope : String,
) -> String {
  let res = match result {
    Object(o) => {
      let f = o.copy()
      let _ = if !f.contains("ttlMs") {
        f["ttlMs"] = Json::number(ttl_ms.to_double(), repr=ttl_ms.to_string())
      }
      let _ = if !f.contains("cacheScope") {
        f["cacheScope"] = Json::string(cache_scope)
      }
      Json::object(f)
    }
    _ => result
  }
  jsonrpc_success_str(s, id, res)
}

///|
fn pub_list(s : S, id : RId, k : String, a : Array[Json]) -> String {
  jsonrpc_cacheable_success_str(
    s,
    id,
    Json::object(Map::from_array([(k, Json::array(a))])),
    60000,
    "public",
  )
}

///|
fn jsonrpc_error_str(
  id : RId,
  code : Int32,
  message : String,
  data~ : Json? = None,
) -> String {
  let err : MapJ = {
    "code": Json::number(code.to_double()),
    "message": Json::string(message),
  }
  let _ = if data is Some(d) { err["data"] = d }
  Json::object({
    "jsonrpc": "2.0",
    "id": id.to_json(),
    "error": Json::object(err),
  }).stringify()
}

///|
fn jsonrpc_error_str_no_id(code : Int32, message : String) -> String {
  Json::object({
    "jsonrpc": "2.0",
    "error": { "code": code, "message": message },
  }).stringify()
}

///|
fn jsonrpc_error_from(id : RId, err : Err) -> String {
  Json::object({
    "jsonrpc": "2.0",
    "id": id.to_json(),
    "error": err.to_jsonrpc_error(),
  }).stringify()
}

///|
fn request_meta(params : Json) -> MapJ? {
  if params is { "_meta": Object(m), .. } {
    Some(m)
  } else {
    None
  }
}

///|
fn check_protocol_version(id : RId, params : Json) -> String? {
  guard request_meta(params) is Some(m) &&
    m.get("io.modelcontextprotocol/protocolVersion") is Some(String(v)) else {
    return Some(
      jsonrpc_error_str(
        id, -32602, "Missing required _meta field: io.modelcontextprotocol/protocolVersion",
      ),
    )
  }
  if v != @types.ProtocolVersion {
    return Some(
      jsonrpc_error_from(
        id,
        @types.UnsupportedProtocolVersion(
          "Unsupported protocol version",
          supported=[@types.ProtocolVersion],
          requested=v,
        ),
      ),
    )
  }
  guard m.get("io.modelcontextprotocol/clientCapabilities") is Some(cv) else {
    return Some(
      jsonrpc_error_str(
        id, -32602, "Missing required _meta field: io.modelcontextprotocol/clientCapabilities",
      ),
    )
  }
  if !(cv is Object(cm) && cm.is_empty()) {
    ignore(ClientCapabilities::from_json(cv)) catch {
      e => return Some(jsonrpc_error_from(id, e))
    }
  }
  if m.get("progressToken") is Some(tok) {
    ignore(ProgressToken::from_json(tok)) catch {
      e => return Some(jsonrpc_error_from(id, e))
    }
  }
  None
}

///|
fn check_required_capabilities(params : Json, input_requests : InReqs) -> Err? {
  let m = request_meta(params).unwrap_or(Map([]))
  let caps = ClientCapabilities::from_json(
    m.get("io.modelcontextprotocol/clientCapabilities").unwrap_or({}),
  ) catch {
    e => return Some(e)
  }
  let missing : MapJ = Map([])
  for k, e in input_requests {
    validate_generated_input(e) catch {
      err =>
        return Some(
          @types.InternalError(
            "Invalid server input request '" + k + "': \{Repr(err)}",
          ),
        )
    }
    match e.method_name {
      @types.RootsList =>
        ignore(if caps.roots is None { missing["roots"] = {} })
      @types.ElicitationCreate => {
        let mode = if e.params is { "mode": String("url"), .. } {
          "url"
        } else {
          "form"
        }
        let ok = match caps.elicitation {
          None => false
          Some(c) =>
            if mode == "url" {
              c.url is Some(_)
            } else {
              c.form is Some(_) || c.url is None
            }
        }
        if !ok {
          let req = if missing.get("elicitation") is Some(Object(f)) {
            f
          } else {
            Map([])
          }
          req[mode] = {}
          missing["elicitation"] = Json::object(req)
        }
      }
      @types.SamplingCreateMessage => {
        let tools = e.params is Object(f) &&
          (f.contains("tools") || f.contains("toolChoice"))
        let ok = caps.sampling is Some(c) && (!tools || c.tools is Some(_))
        let _ = if !ok {
          missing["sampling"] = if tools { { "tools": {} } } else { {} }
        }
      }
    }
  }
  if missing.is_empty() {
    None
  } else {
    let required = ClientCapabilities::from_json(Json::object(missing)) catch {
      e => return Some(e)
    }
    Some(
      @types.MissingRequiredClientCapability(
        "Client did not declare required capability",
        required~,
      ),
    )
  }
}

///|
fn handle_discover(s : S, id : RId) -> String {
  let r : MapJ = {
    "supportedVersions": [@types.ProtocolVersion],
    "capabilities": s.capabilities().to_json(),
  }
  let _ = if s.instructions is Some(i) { r["instructions"] = Json::string(i) }
  jsonrpc_cacheable_success_str(s, id, Json::object(r), 3600000, "public")
}

///|
fn extract_json_string(j : Json, k : String) -> String? {
  if j is Object(o) && o.get(k) is Some(String(s)) {
    Some(s)
  } else {
    None
  }
}

///|
fn restore_request_context(
  s : S,
  ctx : Ctx,
  m : String,
  params : Json,
  salient : Json,
) -> Ctx raise Err {
  guard params is Object(f) else {
    raise @types.InvalidParams("Request params must be an object")
  }
  let resps = match f.get("inputResponses") {
    None => Map([])
    Some(Object(r)) => r.copy()
    Some(_) => raise @types.InvalidParams("inputResponses must be an object")
  }
  let state = match f.get("requestState") {
    None => {
      for _, r in resps {
        @validation.check_unbound_input_response(r)
      }
      None
    }
    Some(String(blob)) => {
      guard s.request_state_codec is Some(codec) else {
        raise @types.InvalidParams("requestState is not enabled on this server")
      }
      let p = codec.open(
        blob,
        {
          principal: ctx.principal.map(p => p.id),
          request_method: m,
          params: salient,
        },
        now=(s.clock)(),
      )
      guard p is Some(pl) else {
        raise @types.InvalidParams("requestState verification failed")
      }
      Some(restore_input_state(pl.state, resps))
    }
    Some(_) => raise @types.InvalidParams("requestState must be a string")
  }
  { ..ctx, input_responses: resps, continuation_state: state, }
}

///|
fn finish_input_required(
  s : S,
  ctx : Ctx,
  m : String,
  params : Json,
  salient : Json,
  state : Json,
  reqs : InReqs,
) -> String {
  let id = ctx.request_id
  if check_required_capabilities(params, reqs) is Some(e) {
    return jsonrpc_error_from(id, e)
  }
  guard s.request_state_codec is Some(codec) else {
    return jsonrpc_error_from(
      id,
      @types.InternalError(
        "Handler requested client input but server has no requestState codec",
      ),
    )
  }
  let now = (s.clock)()
  let blob = codec.seal(
    {
      principal: ctx.principal.map(p => p.id),
      expires_at: now + 300,
      request_method: m,
      params_digest: params_digest(salient),
      state: sealed_input_state(state, reqs),
    },
    now~,
  )
  jsonrpc_input_required_str(s, id, reqs, request_state=Some(blob))
}

///|
fn handle_tools_list(s : S, id : RId) -> String {
  let reg = s.registry
  if !reg.sorted_definition_jsons_valid || reg.cached_list_result.is_empty() {
    let f : MapJ = {
      "tools": Json::array(reg.list_tool_jsons()),
      "ttlMs": Json::number(60000.0, repr="60000"),
      "cacheScope": "public",
    }
    reg.cached_list_result = with_server_meta(s, Json::object(f)).stringify()
    reg.last_list_req = ""
    reg.last_list_resp = ""
  }
  "{\"jsonrpc\":\"2.0\",\"id\":" +
  id.to_json_string() +
  ",\"result\":" +
  reg.cached_list_result +
  "}"
}

///|
fn extract_name_args(
  id : RId,
  params : Json,
  kind : String,
) -> Result[(String, Json, Json), String] {
  guard extract_json_string(params, "name") is Some(name) else {
    return Err(jsonrpc_error_str(id, -32602, "Missing 'name' parameter"))
  }
  guard params is Object(f) else {
    return Err(
      jsonrpc_error_str(id, -32602, "Request params must be an object"),
    )
  }
  let args = f.get("arguments").unwrap_or({})
  guard args is Object(_) else {
    return Err(
      jsonrpc_error_str(id, -32602, kind + " arguments must be an object"),
    )
  }
  Ok((name, args, ({ "name": name, "arguments": args } : Json)))
}

///|
async fn handle_tools_call(s : S, ctx : Ctx, params : Json) -> String {
  let id = ctx.request_id
  let (name, args, salient) = match extract_name_args(id, params, "Tool") {
    Ok(v) => v
    Err(e) => return e
  }
  let ctx = restore_request_context(s, ctx, "tools/call", params, salient) catch {
    e => return jsonrpc_error_from(id, e)
  }
  let out = s.registry.call_tool(name, ctx, args) catch {
    Err::_ as e => {
      ctx.cancellation_token.throw_if_cancelled()
      return jsonrpc_error_from(id, e)
    }
    e => raise e
  }
  ctx.cancellation_token.throw_if_cancelled()
  match out {
    @tool.Complete(tr) => {
      let r = tr.to_json()
      ignore(ToolResult::from_json(r)) catch {
        _ =>
          return jsonrpc_error_str(
            id, -32603, "Handler returned an invalid tool result",
          )
      }
      jsonrpc_success_str(s, id, r)
    }
    @tool.InputRequired(input_requests~, state~) =>
      finish_input_required(
        s, ctx, "tools/call", params, salient, state, input_requests,
      )
  }
}

///|
fn handle_resources_list(s : S, id : RId) -> String {
  pub_list(
    s,
    id,
    "resources",
    s.resource_registry.list_resources().map(ResourceDefinition::to_json),
  )
}

///|
fn handle_resources_templates_list(s : S, id : RId) -> String {
  pub_list(
    s,
    id,
    "resourceTemplates",
    s.resource_registry
    .list_templates()
    .map(ResourceTemplateDefinition::to_json),
  )
}

///|
async fn handle_resources_read(s : S, ctx : Ctx, params : Json) -> String {
  let id = ctx.request_id
  guard extract_json_string(params, "uri") is Some(uri) else {
    return jsonrpc_error_str(id, -32602, "Missing 'uri' parameter")
  }
  let salient : Json = { "uri": uri }
  let ctx = restore_request_context(s, ctx, "resources/read", params, salient) catch {
    e => return jsonrpc_error_from(id, e)
  }
  guard s.resource_registry.resources.get(uri) is Some(entry) else {
    return jsonrpc_error_str(id, -32602, "Resource not found: " + uri)
  }
  let res = (entry.handler)(ctx, salient) catch {
    Err::_ as e => {
      ctx.cancellation_token.throw_if_cancelled()
      return jsonrpc_error_from(id, e)
    }
    e => raise e
  }
  ctx.cancellation_token.throw_if_cancelled()
  let out = match res {
    Ok(o) => o
    Err(e) => return jsonrpc_error_from(id, e)
  }
  ctx.cancellation_token.throw_if_cancelled()
  match out {
    @resource.Complete(rr) => {
      let r = rr.to_json()
      ignore(ResourceReadResult::from_json(r)) catch {
        _ =>
          return jsonrpc_error_str(
            id, -32603, "Handler returned an invalid resource result",
          )
      }
      jsonrpc_cacheable_success_str(s, id, r, 30000, "private")
    }
    @resource.InputRequired(input_requests~, state~) =>
      finish_input_required(
        s, ctx, "resources/read", params, salient, state, input_requests,
      )
  }
}

///|
fn handle_prompts_list(s : S, id : RId) -> String {
  pub_list(
    s,
    id,
    "prompts",
    s.prompt_registry.list_prompts().map(PromptDefinition::to_json),
  )
}

///|
async fn handle_prompts_get(s : S, ctx : Ctx, params : Json) -> String {
  let id = ctx.request_id
  let (name, args, salient) = match extract_name_args(id, params, "Prompt") {
    Ok(v) => v
    Err(e) => return e
  }
  let ctx = restore_request_context(s, ctx, "prompts/get", params, salient) catch {
    e => return jsonrpc_error_from(id, e)
  }
  guard s.prompt_registry.prompts.get(name) is Some(entry) else {
    return jsonrpc_error_str(id, -32601, "Prompt not found: " + name)
  }
  let res = (entry.handler)(ctx, args) catch {
    Err::_ as e => {
      ctx.cancellation_token.throw_if_cancelled()
      return jsonrpc_error_from(id, e)
    }
    e => raise e
  }
  ctx.cancellation_token.throw_if_cancelled()
  let out = match res {
    Ok(o) => o
    Err(e) => return jsonrpc_error_from(id, e)
  }
  ctx.cancellation_token.throw_if_cancelled()
  match out {
    @prompt.Complete(pr) => {
      let r = pr.to_json()
      ignore(GetPromptResult::from_json(r)) catch {
        _ =>
          return jsonrpc_error_str(
            id, -32603, "Handler returned an invalid prompt result",
          )
      }
      jsonrpc_success_str(s, id, r)
    }
    @prompt.InputRequired(input_requests~, state~) =>
      finish_input_required(
        s, ctx, "prompts/get", params, salient, state, input_requests,
      )
  }
}
