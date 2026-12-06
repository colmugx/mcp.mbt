///|
pub(all) struct ServerRequest {
  message : String
  reply : QStr
}

///|
pub(all) struct ActiveSubscription {
  filter : SubscriptionFilter
  reply : QStr
  subscription_id : String
  cancellation_token : Tok
  cancellation_registration : @runtime.CancellationRegistration
}

///|
pub(all) struct SubscriptionFilter {
  mut tools_list_changed : Bool
  mut prompts_list_changed : Bool
  mut resources_list_changed : Bool
  mut resource_subscriptions : Array[String]
}

///|
pub fn SubscriptionFilter::empty() -> SubscriptionFilter {
  {
    tools_list_changed: false,
    prompts_list_changed: false,
    resources_list_changed: false,
    resource_subscriptions: [],
  }
}

///|
pub fn SubscriptionFilter::matches(
  s : Self,
  k : SubscriptionNotificationKind,
) -> Bool {
  match k {
    ToolsListChanged => s.tools_list_changed
    PromptsListChanged => s.prompts_list_changed
    ResourcesListChanged => s.resources_list_changed
    ResourceUpdated(uri~) => s.resource_subscriptions.contains(uri)
  }
}

///|
fn tag_notification_with_subscription(
  n_json : String,
  id_str : String,
) -> String {
  let j = @validation.parse_json(n_json) catch { _ => return n_json }
  guard j is Object(o) else { return n_json }
  let p = match o.get("params") {
    Some(Object(p)) => p
    _ => {
      let p : MapJ = Map([])
      o["params"] = Json::object(p)
      p
    }
  }
  let m = match p.get("_meta") {
    Some(Object(m)) => m
    _ => {
      let m : MapJ = Map([])
      p["_meta"] = Json::object(m)
      m
    }
  }
  let id = RId::from_json(@validation.parse_json(id_str)) catch {
    _ => return n_json
  }
  m["io.modelcontextprotocol/subscriptionId"] = id.to_json()
  j.stringify()
}

///|
pub struct MCPServer {
  name : String
  version : String
  title : String?
  description : String?
  instructions : String?
  auth_config : @transport.AuthConfig?
  request_state_codec : AesGcmStateCodec?
  clock : () -> Int32
  registry : ToolRegistry
  resource_registry : ResourceRegistry
  prompt_registry : PromptRegistry
  skill_entries : Map[String, Skill]
  completion_registry : CompletionRegistry?
  tools_enabled : Bool?
  resources_enabled : Bool?
  prompts_enabled : Bool?
  subscriptions : Map[String, ActiveSubscription]
  active_requests : Map[String, Tok]
  mut next_scope_id : Int32
}

///|
pub fn S::MCPServer(name : String, version : String) -> Self {
  {
    name,
    version,
    title: None,
    description: None,
    instructions: None,
    auth_config: None,
    request_state_codec: None,
    clock: () => (@async.now() / 1000).to_int(),
    registry: ToolRegistry::ToolRegistry(),
    resource_registry: ResourceRegistry::ResourceRegistry(),
    prompt_registry: PromptRegistry::PromptRegistry(),
    skill_entries: Map([]),
    completion_registry: None,
    tools_enabled: None,
    resources_enabled: None,
    prompts_enabled: None,
    subscriptions: Map([]),
    active_requests: Map([]),
    next_scope_id: 0,
  }
}

///|
fn S::register_tool(
  s : Self,
  n : String,
  d : String,
  sc : Json,
  h : ToolH,
) -> Unit raise Err {
  s.registry.register(n, d, sc, h)
}

///|
fn S::register_resource(
  s : Self,
  u : String,
  n : String,
  d : String,
  m : String,
  h : SimpleResH,
) -> Unit {
  s.resource_registry.register_simple(u, n, d, m, h)
}

///|
fn S::register_prompt(
  s : Self,
  n : String,
  d : String,
  a : PArgs,
  h : SimplePromptH,
) -> Unit {
  s.prompt_registry.register_simple(n, d, a, h)
}

///|
let no_cancel : Tok = Tok::new()

///|
pub async fn S::handle_request(
  s : Self,
  request_json : String,
  principal? : Principal,
  cancellation_token~ : Tok = no_cancel,
  progress_reporter? : ProgressReporter,
) -> String {
  let reg = s.registry
  if !cancellation_token.is_cancelled() &&
    reg.sorted_definition_jsons_valid &&
    reg.last_list_resp.length() > 0 &&
    request_json == reg.last_list_req &&
    s.tools_are_enabled() {
    return reg.last_list_resp
  }
  match parse_request_message(request_json) {
    Err(resp) => resp
    Ok(req) =>
      if req.method_name == "tools/list" &&
        !cancellation_token.is_cancelled() &&
        s.tools_are_enabled() &&
        check_protocol_version(req.id, req.params) is None {
        let resp = handle_tools_list(s, req.id)
        reg.last_list_req = request_json
        reg.last_list_resp = resp
        resp
      } else {
        s.handle_parsed_request(
          req,
          principal?,
          cancellation_token~,
          progress_reporter?,
        )
      }
  }
}

///|
fn parse_request_message(
  request_json : String,
) -> Result[JsonRpcRequest, String] {
  let p = @validation.parse_json(request_json) catch {
    _ => return Err(jsonrpc_error_str_no_id(-32700, "Parse error"))
  }
  parse_decoded_request_message(p)
}

///|
fn parse_decoded_request_message(p : Json) -> Result[JsonRpcRequest, String] {
  try JsonRpcRequest::from_json(p) catch {
    e =>
      Err(
        Json::object({ "jsonrpc": "2.0", "error": e.to_jsonrpc_error() }).stringify(),
      )
  } noraise {
    r => Ok(r)
  }
}

///|
fn is_fast_method(m : String) -> Bool {
  m
  is ("server/discover"
  | "tools/list"
  | "resources/list"
  | "resources/templates/list"
  | "prompts/list")
}

///|
fn is_notification_json(j : Json) -> Bool {
  j is { "id"? : None, "method": String(_), .. }
}

///|
async fn S::handle_parsed_request(
  s : Self,
  req : JsonRpcRequest,
  principal? : Principal,
  cancellation_token~ : Tok = no_cancel,
  progress_reporter? : ProgressReporter,
) -> String {
  cancellation_token.throw_if_cancelled()
  if check_protocol_version(req.id, req.params) is Some(err_resp) {
    return err_resp
  }
  let enabled = match req.method_name {
    "tools/list" | "tools/call" => s.tools_are_enabled()
    "resources/list" | "resources/templates/list" | "resources/read" =>
      s.resources_are_enabled()
    "skills/list" | "skills/get" | "resources/directory/read" =>
      s.skills_are_enabled()
    "prompts/list" | "prompts/get" => s.prompts_are_enabled()
    "completion/complete" => s.completion_registry is Some(_)
    _ => true
  }
  if !enabled {
    return jsonrpc_error_str(
      req.id,
      -32601,
      "Capability is not enabled for " + req.method_name,
    )
  }
  let mk_ctx = () => {
    let meta = if req.params is { "_meta": Object(m), .. } {
      m
    } else {
      Map([])
    }
    Ctx::new(
      req.id,
      meta~,
      principal?,
      cancellation_token~,
      progress_reporter?,
    )
  }
  match req.method_name {
    "server/discover" => handle_discover(s, req.id)
    "tools/list" => handle_tools_list(s, req.id)
    "tools/call" => handle_tools_call(s, mk_ctx(), req.params)
    "resources/list" => handle_resources_list(s, req.id)
    "resources/templates/list" => handle_resources_templates_list(s, req.id)
    "resources/read" => handle_resources_read(s, mk_ctx(), req.params)
    "resources/directory/read" =>
      handle_resource_directory_read(s, req.id, req.params)
    "skills/list" => handle_skills_list(s, req.id, req.params)
    "skills/get" => handle_skills_get(s, req.id, req.params)
    "prompts/list" => handle_prompts_list(s, req.id)
    "prompts/get" => handle_prompts_get(s, mk_ctx(), req.params)
    "completion/complete" => handle_completion(s, mk_ctx(), req.params)
    "initialize" =>
      jsonrpc_error_str(
        req.id,
        -32601,
        "Method not found: initialize — this server speaks MCP 2026-07-28; supportedVersions: [\"2026-07-28\"]",
      )
    _ =>
      jsonrpc_error_str(req.id, -32601, "Method not found: " + req.method_name)
  }
}

///|
fn subscriptions_acknowledged_str(id : RId, f : SubscriptionFilter) -> String {
  let ack : MapJ = Map([])
  let _ = if f.tools_list_changed { ack["toolsListChanged"] = true }
  let _ = if f.prompts_list_changed { ack["promptsListChanged"] = true }
  let _ = if f.resources_list_changed { ack["resourcesListChanged"] = true }
  let _ = if !f.resource_subscriptions.is_empty() {
    ack["resourceSubscriptions"] = Json::array(
      f.resource_subscriptions.map(Json::string),
    )
  }
  Json::object({
    "jsonrpc": "2.0",
    "method": "notifications/subscriptions/acknowledged",
    "params": {
      "_meta": { "io.modelcontextprotocol/subscriptionId": id.to_json() },
      "notifications": Json::object(ack),
    },
  }).stringify()
}

///|
fn parse_subscription_filter(params : Json) -> SubscriptionFilter raise Err {
  guard params is { "notifications": Object(f), .. } else {
    raise @types.InvalidParams(
      "subscriptions/listen requires a notifications object",
    )
  }
  let out = SubscriptionFilter::empty()
  for k in ["toolsListChanged", "promptsListChanged", "resourcesListChanged"] {
    match f.get(k) {
      None | Some(False) => ()
      Some(True) =>
        match k {
          "toolsListChanged" => out.tools_list_changed = true
          "promptsListChanged" => out.prompts_list_changed = true
          _ => out.resources_list_changed = true
        }
      Some(_) =>
        raise @types.InvalidParams(
          "Subscription filter '" + k + "' must be boolean",
        )
    }
  }
  match f.get("resourceSubscriptions") {
    None => ()
    Some(Array(us)) =>
      for u in us {
        guard u is String(s) else {
          raise @types.InvalidParams(
            "resourceSubscriptions must contain URI strings",
          )
        }
        out.resource_subscriptions.push(s)
      }
    Some(_) =>
      raise @types.InvalidParams("resourceSubscriptions must be an array")
  }
  out
}

///|
async fn S::handle_subscriptions_listen(
  s : Self,
  req : JsonRpcRequest,
  reply : QStr,
  scope~ : String = "",
  cancellation_token~ : Tok = Tok::new(),
) -> Unit {
  cancellation_token.throw_if_cancelled()
  let requested = parse_subscription_filter(req.params) catch {
    e => return reply.put(jsonrpc_error_from(req.id, e))
  }
  let filter = s.supported_subscription_filter(requested)
  let subscription_id = req.id.to_json_string()
  let key = scoped_request_key(scope, req.id.key())
  if s.active_requests.contains(key) || s.subscriptions.contains(key) {
    return reply.put(
      jsonrpc_error_str(req.id, -32600, "Duplicate active request id"),
    )
  }
  let cancellation_registration = cancellation_token.on_cancel(() => {
    s.subscriptions.remove(key)
  })
  s.subscriptions[key] = {
    filter,
    reply,
    subscription_id,
    cancellation_token,
    cancellation_registration,
  }
  reply.put(subscriptions_acknowledged_str(req.id, filter)) catch {
    _ => {
      cancellation_registration.dispose()
      s.subscriptions.remove(key)
    }
  }
}

///|
async fn S::notify_subscriptions(
  s : Self,
  kind : SubscriptionNotificationKind,
  n : @types.Notification,
) -> Unit {
  let n_json = n.to_jsonrpc_string()
  for id in s.subscriptions.keys().to_array() {
    if s.subscriptions.get(id) is Some(sub) && sub.filter.matches(kind) {
      sub.reply.put(
        tag_notification_with_subscription(n_json, sub.subscription_id),
      ) catch {
        _ => {
          sub.cancellation_registration.dispose()
          s.subscriptions.remove(id)
        }
      }
    }
  }
}

///|
pub async fn S::notify_tools_list_changed(s : Self) -> Unit {
  s.notify_subscriptions(
    ToolsListChanged,
    @types.tools_list_changed_notification(),
  )
}

///|
pub async fn S::notify_resources_list_changed(s : Self) -> Unit {
  s.notify_subscriptions(
    ResourcesListChanged,
    @types.resources_list_changed_notification(),
  )
}

///|
pub async fn S::notify_resource_updated(s : Self, uri : String) -> Unit {
  s.notify_subscriptions(
    ResourceUpdated(uri~),
    @types.resources_updated_notification(uri),
  )
}

///|
pub async fn S::notify_prompts_list_changed(s : Self) -> Unit {
  s.notify_subscriptions(
    PromptsListChanged,
    @types.prompts_list_changed_notification(),
  )
}

///|
pub async fn S::close_subscription(
  s : Self,
  subscription_id : String,
  scope~ : String = "",
) -> Unit {
  let id = RId::from_json(@validation.parse_json(subscription_id))
  let key = scoped_request_key(scope, id.key())
  if s.subscriptions.get(key) is Some(sub) {
    let id_j = @validation.parse_json(sub.subscription_id)
    let resp = Json::object({
      "jsonrpc": "2.0",
      "id": id_j,
      "result": {
        "resultType": "complete",
        "_meta": { "io.modelcontextprotocol/subscriptionId": id_j },
      },
    }).stringify()
    sub.reply.put(resp) catch {
      _ => ()
    }
    sub.cancellation_registration.dispose()
    s.subscriptions.remove(key)
  }
}

///|
fn S::handle_inbound_parsed_notification(
  s : Self,
  j : Json,
  scope~ : String = "",
) -> Unit {
  if j
    is {
      "method": String("notifications/cancelled"),
      "params": { "requestId": v, .. },
      ..
    } {
    let rid = Some(RId::from_json(v).key()) catch { _ => None }
    if rid is Some(id) {
      let key = scoped_request_key(scope, id)
      let _ = if s.active_requests.get(key) is Some(t) { t.cancel() }
      if s.subscriptions.get(key) is Some(sub) {
        sub.cancellation_registration.dispose()
        s.subscriptions.remove(key)
        sub.cancellation_token.cancel()
      }
    }
  }
}

///|
async fn S::handle_server_request(
  s : Self,
  req : ServerRequest,
  group : @async.TaskGroup,
  scope~ : String = "",
  principal? : Principal,
  cancellation_token~ : Tok = Tok::new(),
) -> Unit {
  let parsed = @validation.parse_json(req.message) catch {
    _ => {
      let _ = if !cancellation_token.is_cancelled() {
        req.reply.put(jsonrpc_error_str_no_id(-32700, "Parse error")) catch {
          _ => ()
        }
      }
      return
    }
  }
  s.handle_decoded_server_request(
    parsed,
    req.reply,
    group,
    scope~,
    principal?,
    cancellation_token~,
  )
}

///|
async fn S::handle_decoded_server_request(
  s : Self,
  parsed : Json,
  reply : QStr,
  group : @async.TaskGroup,
  scope~ : String,
  principal? : Principal,
  cancellation_token~ : Tok,
) -> Unit {
  if is_notification_json(parsed) {
    return s.handle_inbound_parsed_notification(parsed, scope~)
  }
  let _ = if cancellation_token.is_cancelled() { return }
  match parse_decoded_request_message(parsed) {
    Err(resp) => reply.put(resp) catch { _ => () }
    Ok(req) =>
      if check_protocol_version(req.id, req.params) is Some(err) {
        reply.put(err) catch {
          _ => ()
        }
      } else if req.method_name == "subscriptions/listen" {
        s.handle_subscriptions_listen(req, reply, scope~, cancellation_token~)
      } else {
        s.dispatch_runtime_request(
          req, reply, group, scope, principal, cancellation_token,
        )
      }
  }
}

///|
pub fn[T : Tool] S::with_tool(s : Self, tool : T) -> Self raise Err {
  s.registry.register_trait_tool(tool)
  s
}

///|
pub fn S::tool(
  s : Self,
  name : String,
  description : String,
  input_schema : Json,
  h : SimpleToolH,
) -> Self raise Err {
  s.register_tool(name, description, input_schema, (c, a) => {
    h(c, a).map(r => @tool.ToolCallOutcome::Complete(r))
  })
  s
}

///|
pub fn S::tool_definition(
  s : Self,
  definition : ToolDefinition,
  handler : ToolH,
  schema_resources? : MapJ,
  input_base_uri? : String,
  output_base_uri? : String,
) -> Self raise Err {
  s.registry.register_definition(
    definition,
    handler,
    schema_resources?,
    input_base_uri?,
    output_base_uri?,
  )
  s
}

///|
pub fn[T : Resource] S::with_resource(s : Self, r : T) -> Self {
  s.resource_registry.register_simple(
    r.uri(),
    r.name(),
    r.description(),
    r.mime_type(),
    c => r.read(c),
  )
  s
}

///|
pub fn S::resource(
  s : Self,
  uri : String,
  name : String,
  description : String,
  mime_type : String,
  h : SimpleResH,
) -> Self {
  s.register_resource(uri, name, description, mime_type, h)
  s
}

///|
pub fn S::resource_definition(
  s : Self,
  d : ResourceDefinition,
  h : ResH,
) -> Self {
  s.resource_registry.register_definition(d, h)
  s
}

///|
pub fn S::resource_template_definition(
  s : Self,
  d : ResourceTemplateDefinition,
) -> Self {
  s.resource_registry.templates[d.uri_template] = d
  s
}

///|
pub fn[T : Prompt] S::with_prompt(s : Self, p : T) -> Self {
  s.prompt_registry.register_simple(p.name(), p.description(), p.arguments(), (
    c,
    j,
  ) => p.get(c, j))
  s
}

///|
pub fn S::prompt(
  s : Self,
  name : String,
  description : String,
  arguments : PArgs,
  h : SimplePromptH,
) -> Self {
  s.register_prompt(name, description, arguments, h)
  s
}

///|
pub fn S::prompt_definition(
  s : Self,
  d : PromptDefinition,
  h : PromptH,
) -> Self {
  s.prompt_registry.register_definition(d, h)
  s
}

///|
pub fn S::resource_template(
  s : Self,
  uri_template~ : String,
  name~ : String,
  description~ : String = "",
  mime_type~ : String = "",
) -> Self {
  let d = if description == "" { None } else { Some(description) }
  let m = if mime_type == "" { None } else { Some(mime_type) }
  s.resource_template_definition(
    ResourceTemplateDefinition::new(
      uri_template,
      name,
      description?=d,
      mime_type?=m,
    ),
  )
}

///|
pub fn S::resource_mrtr(
  s : Self,
  uri : String,
  name : String,
  description : String,
  mime_type : String,
  h : ResH,
) -> Self {
  s.resource_registry.register(uri, name, description, mime_type, h)
  s
}

///|
pub fn[T : ResourceMRTR] S::with_resource_mrtr(s : Self, r : T) -> Self {
  s.resource_registry.register(
    r.uri(),
    r.name(),
    r.description(),
    r.mime_type(),
    (c, p) => r.read(c, p),
  )
  s
}

///|
pub fn S::prompt_mrtr(
  s : Self,
  name : String,
  description : String,
  arguments : PArgs,
  h : PromptH,
) -> Self {
  s.prompt_registry.register(name, description, arguments, h)
  s
}

///|
pub fn[T : PromptMRTR] S::with_prompt_mrtr(s : Self, p : T) -> Self {
  s.prompt_registry.register(p.name(), p.description(), p.arguments(), (c, j) => {
    p.get(c, j)
  })
  s
}

///|
pub fn S::with_title(s : Self, title : String) -> Self {
  s.registry.cached_list_result = ""
  s.registry.last_list_resp = ""
  { ..s, title: Some(title), }
}

///|
pub fn S::with_description(s : Self, d : String) -> Self {
  s.registry.cached_list_result = ""
  s.registry.last_list_resp = ""
  { ..s, description: Some(d), }
}

///|
pub fn S::with_instructions(s : Self, i : String) -> Self {
  { ..s, instructions: Some(i), }
}

///|
pub fn S::with_auth(s : Self, auth : @transport.AuthConfig) -> Self {
  { ..s, auth_config: Some(auth), }
}

///|
pub fn S::with_request_state_codec(s : Self, c : AesGcmStateCodec) -> Self {
  { ..s, request_state_codec: Some(c), }
}

///|
pub fn S::with_clock(s : Self, clock : () -> Int32) -> Self {
  { ..s, clock, }
}

///|
pub async fn S::run_stdio(s : Self) -> Unit raise TransportError {
  let transport = @transport.StdioTransport::StdioTransport()
  @async.with_task_group(group => {
    let scope = s.new_request_scope()
    defer s.cancel_scope(scope)
    let q : QStr = @aqueue.Queue(kind=@aqueue.Kind::Unbounded)
    group.spawn_bg(() => {
      while true {
        let r = q.get() catch { _ => break }
        transport.send(r) catch {
          _ => ()
        }
      }
    })
    while true {
      match transport.receive() {
        None => {
          q.close()
          transport.close()
          break
        }
        Some(m) =>
          s.handle_server_request({ message: m, reply: q, }, group, scope~) catch {
            _ => ()
          }
      }
    }
  }) catch {
    e => raise @types.ReadError("TaskGroup error: " + e.to_string())
  }
}

///|
pub async fn S::run_http(
  s : Self,
  port~ : Int32 = 4240,
  path~ : String = "/mcp",
) -> Unit raise TransportError {
  @async.with_task_group(group => {
    let ht = @transport.HttpTransport::HttpTransport(port~, endpoint_path=path)
    let ht = match s.auth_config {
      Some(a) => ht.with_auth(a)
      None => ht
    }
    group.spawn_bg(async fn() { ht.start() })
    ht.set_tool_schema_resolver(n => {
      s.registry.tools.get(n).map(e => e.definition.input_schema)
    })
    while true {
      match ht.receive_decoded_request() {
        None => {
          ht.close()
          break
        }
        Some(dec) => {
          let env = dec.envelope
          s.handle_decoded_server_request(
            dec.parsed,
            env.reply,
            group,
            scope=s.new_request_scope(),
            principal?=env.principal,
            cancellation_token=env.cancellation_token,
          ) catch {
            _ => ()
          }
        }
      }
    }
  }) catch {
    e => raise @types.ReadError("TaskGroup error: " + e.to_string())
  }
}
