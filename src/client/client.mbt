///|
struct RequestIdCounter {
  mut next_id : Int32
}

///|
fn RequestIdCounter::next(s : Self) -> Int32 {
  s.next_id += 1
  s.next_id
}

///|
pub struct MCPClient {
  client_name : String
  client_version : String
  capabilities : CCaps
  request_meta_cache : Json
  transport : AnyT
  id_counter : RequestIdCounter
  mut server_capabilities : SCaps?
  mut server_info : ServerInfo?
  notification_handlers : NotificationHandlers
  subscription_handlers : Map[String, (Json) -> Unit]
  sampling_handler : SampH?
  roots_handler : RootsH?
  elicitation_handler : ElicitH?
  response_map : Map[String, @aqueue.Queue[RoutedResponse]]
  request_cancellations : Map[String, (String?) -> Unit]
  receive_mutex : @async.Mutex
  mut event_loop_started : Bool
  mut legacy_mode : Bool
  mut backend : ClientBackend
}

///|
pub struct RoutedResponse {
  raw : String
  parsed : Json
}

///|
fn MCPClient::MCPClient(
  name~ : String,
  version~ : String,
  transport~ : AnyT,
  capabilities~ : CCaps = CCaps::new(),
) -> Self {
  {
    client_name: name,
    client_version: version,
    capabilities,
    request_meta_cache: build_request_meta(name, version, capabilities),
    transport,
    id_counter: { next_id: 0, },
    server_capabilities: None,
    server_info: None,
    notification_handlers: NotificationHandlers::empty(),
    subscription_handlers: Map([]),
    sampling_handler: None,
    roots_handler: None,
    elicitation_handler: None,
    response_map: Map([]),
    request_cancellations: Map([]),
    receive_mutex: @async.Mutex::Mutex(),
    event_loop_started: false,
    legacy_mode: false,
    backend: ClientBackend::Modern,
  }
}

///|
#derive(Eq)
pub(all) enum ProtocolEra {
  Auto
  Legacy
  Modern
}

///|
fn MCPClient::from_legacy(
  name : String,
  version : String,
  l : @legacy.LegacyClient,
) -> Self {
  let c = MCPClient::MCPClient(
    name~,
    version~,
    transport=AnyT::Stdio(@transport.StdioTransport::StdioTransport()),
  )
  c.backend = Legacy(l)
  c.legacy_mode = true
  c
}

///|
async fn handle_probe_err(
  t : AnyT,
  era : ProtocolEra,
  e : Err,
  fallback : async () -> MCPClient,
) -> MCPClient {
  t.close()
  match classify_probe_error(e) {
    ModernError(me) => raise me
    Fatal => raise e
    FallbackLegacy =>
      if era is Modern {
        raise Err::InvalidRequest(
          "era=Modern forbids legacy fallback (connect with era=Legacy for a 2025-11-25 server); probe failure: " +
          e.message(),
        )
      } else {
        fallback()
      }
  }
}

///|
pub async fn MCPClient::connect_http(
  url~ : String,
  name~ : String,
  version~ : String,
  auth_token~ : String = "",
  extra_headers~ : Array[StrPair] = [],
  era~ : ProtocolEra = Auto,
) -> Self {
  let fb = async fn() {
    MCPClient::from_legacy(
      name,
      version,
      @legacy.LegacyClient::connect_http(
        url~,
        name~,
        version~,
        auth_token~,
        extra_headers~,
      ),
    )
  }
  let _ = if era is Legacy { return fb() }
  let transport = AnyT::HttpClient(
    @transport.HttpClientTransport::HttpClientTransport(
      url,
      auth_token~,
      extra_headers~,
    ),
  )
  let client = MCPClient::MCPClient(name~, version~, transport~)
  errdefer transport.close()
  let meta = client.request_meta()
  let probe = () => {
    try send_discover_probe(transport, meta) catch {
      Err::_ as e => Err(e)
      err => raise err
    } noraise {
      caps => Ok(caps)
    }
  }
  let res = match probe() {
    Err(e) if classify_probe_error(e)
      is ModernError(UnsupportedProtocolVersion(_, supported~, ..)) &&
      supported.contains(@types.ProtocolVersion) => probe()
    r => r
  }
  match res {
    Ok(caps) => {
      client.server_capabilities = Some(caps)
      client
    }
    Err(e) => handle_probe_err(transport, era, e, fb)
  }
}

///|
pub async fn MCPClient::connect_stdio(
  cmd~ : String,
  args~ : ArrS = [],
  name~ : String,
  version~ : String,
  extra_env~ : StrMap = {},
  group~ : TaskGroup,
  era~ : ProtocolEra = Auto,
) -> Self {
  let stdio = @transport.StdioClientTransport::StdioClientTransport(
    cmd~,
    args~,
    extra_env~,
  )
  stdio.start(group) catch {
    e => raise Err::InternalError("Stdio start failed: " + e.to_string())
  }
  let transport = AnyT::StdioClient(stdio)
  let fb = async fn() {
    let l = @legacy.LegacyClient::LegacyClient(name~, version~, transport~)
    errdefer transport.close()
    ignore(l.initialize())
    MCPClient::from_legacy(name, version, l)
  }
  let _ = if era is Legacy { return fb() }
  let client = MCPClient::MCPClient(name~, version~, transport~)
  let meta = client.request_meta()
  let probe : Result[SCaps, Err] = @async.with_timeout(3000, async fn() {
    try send_discover_probe(transport, meta) catch {
      Err::_ as e => Err(e)
      e => raise e
    } noraise {
      caps => Ok(caps)
    }
  }) catch {
    _ => Err(TransportError(@types.Timeout))
  }
  match probe {
    Ok(caps) => {
      client.server_capabilities = Some(caps)
      client
    }
    Err(e) => handle_probe_err(transport, era, e, fb)
  }
}

///|
pub fn MCPClient::next_request_id(s : Self) -> Int32 {
  s.id_counter.next()
}

///|
fn MCPClient::request_meta(s : Self, log_level~ : String? = None) -> Json {
  if log_level is None {
    s.request_meta_cache
  } else {
    build_request_meta(
      s.client_name,
      s.client_version,
      s.capabilities,
      log_level~,
    )
  }
}

///|
priv enum OutgoingRequest {
  RawRequest(String)
  StructuredRequest(Json)
}

///|
#warnings("-unused_value")
async fn MCPClient::send_request(
  s : Self,
  request : String,
  request_id? : RId,
) -> String {
  s.send_req(
    RawRequest(request),
    request_id.unwrap_or_else(() => extract_request_id(request)),
  ).raw
}

///|
async fn MCPClient::send_req(
  s : Self,
  request : OutgoingRequest,
  rid : RId,
) -> RoutedResponse {
  let id = rid.key()
  let _ = if s.request_cancellations.contains(id) {
    raise Err::InvalidRequest("Duplicate active request id")
  }
  let (cancelled, reason, ans) : (Ref[Bool], Ref[String?], Ref[RoutedResponse?]) = (
    Ref(false),
    Ref(None),
    Ref(None),
  )
  let status = @async.handle_cancellation(() => {
    @async.with_task_group(group => {
      let owned : Ref[@async.Task[RoutedResponse]?] = Ref(None)
      s.request_cancellations[id] = r => {
        reason.val = r
        cancelled.val = true
        let _ = if owned.val is Some(t) { t.cancel() }
      }
      defer s.request_cancellations.remove(id)
      let task = group.spawn(allow_failure=true, () => {
        let q : @aqueue.Queue[RoutedResponse] = @aqueue.Queue(
          kind=@aqueue.Kind::Unbounded,
        )
        s.response_map[id] = q
        defer s.response_map.remove(id)
        let inner : Ref[RoutedResponse?] = Ref(None)
        @async.with_task_group(g2 => {
          let _ = if !s.event_loop_started {
            g2.spawn_bg(() => s.pump_direct_responses(g2), no_wait=true)
          }
          try {
            match request {
              RawRequest(raw) => s.transport.send(raw)
              StructuredRequest(j) => s.transport.send_json(j)
            }
          } catch {
            e => {
              if @async.is_being_cancelled() {
                s.notify_cancelled_best_effort(rid, reason?=reason.val)
                raise e
              }
              if e is @types.HttpError(st, body) {
                let peer = http_peer_error(body, rid) catch {
                  m =>
                    raise Err::InvalidRequest(
                      "HTTP \{st} error response: \{Repr(m)}",
                    )
                }
                raise peer
              }
              raise Err::InternalError("Send failed: " + e.to_string())
            }
          }
          let resp = q.get() catch {
            e => {
              if @async.is_being_cancelled() {
                s.notify_cancelled_best_effort(rid, reason?=reason.val)
                raise e
              }
              raise Err::InternalError(
                "Response stream closed: " + e.to_string(),
              )
            }
          }
          if resp.parsed is { "result": rj, .. } &&
            parse_server_info_from_result(rj) is Some(i) {
            s.server_info = Some(i)
          }
          inner.val = Some(resp)
        })
        inner.val.unwrap()
      })
      owned.val = Some(task)
      let _ = if cancelled.val { task.cancel() }
      ans.val = Some(
        task.wait() catch {
          e =>
            if cancelled.val && e is @async.WaitedTaskAlreadyCancelled {
              s.notify_cancelled_best_effort(rid, reason?=reason.val)
              raise Err::Cancelled("Request cancelled by client")
            } else {
              raise e
            }
        },
      )
    })
  })
  if status is None {
    s.notify_cancelled_best_effort(rid, reason?=reason.val)
    raise Err::Cancelled("Request cancelled by client")
  }
  ans.val.unwrap()
}

///|
async fn MCPClient::notify_cancelled_best_effort(
  s : Self,
  rid : RId,
  reason? : String,
  wait_ms~ : Int32 = 1000,
) -> Unit {
  if s.transport is AnyT::StdioClient(_) {
    let notif = @types.cancelled_notification(
      rid,
      reason=reason.unwrap_or("client aborted"),
    )
    let t = s.transport
    @async.protect_from_cancel(() => {
      ignore(@async.with_timeout_opt(wait_ms, () => t.send_notification(notif))) catch {
        _ => ()
      }
    })
  }
}

///|
#warnings("-unused_value")
fn MCPClient::maybe_store_server_info(s : Self, response_str : String) -> Unit {
  let j = @validation.parse_json(response_str) catch { _ => return }
  let _ = if j is { "result": rj, .. } &&
    parse_server_info_from_result(rj) is Some(i) {
    s.server_info = Some(i)
  }
}

///|
#warnings("-unused_value")
async fn MCPClient::send_with_mrtr(
  s : Self,
  request : String,
  request_id? : RId,
  max_rounds~ : Int32 = 8,
) -> Json {
  s.send_mrtr_loop(
    RawRequest(request),
    request_id.unwrap_or_else(() => extract_request_id(request)),
    max_rounds,
  )
}

///|
async fn MCPClient::send_mrtr_loop(
  s : Self,
  request : OutgoingRequest,
  rid : RId,
  max_rounds : Int32,
) -> Json {
  let mut req = request
  let mut rid = rid
  for round in 0..<max_rounds {
    let res = parse_jsonrpc_response_decoded(s.send_req(req, rid).parsed)
    match s.check_input_required_result(res) {
      None => return res
      Some(ir) => {
        let _ = if round + 1 == max_rounds {
          raise Err::InternalError("MRTR exceeded max rounds")
        }
        let resps = s.fulfill_input_requests(ir.input_requests)
        let nid = s.next_request_id()
        req = match req {
          RawRequest(r) =>
            RawRequest(build_retry_request(r, nid, resps, ir.request_state))
          StructuredRequest(j) =>
            StructuredRequest(
              build_retry_request_json(j, nid, resps, ir.request_state),
            )
        }
        rid = RId::Int(nid)
      }
    }
  }
  raise Err::InternalError("MRTR exceeded max rounds")
}

///|
priv struct InputRequiredInfo {
  input_requests : Map[String, (String, Json)]
  request_state : String?
}

///|
#warnings("-unused_value")
fn MCPClient::check_input_required(
  s : Self,
  response : String,
) -> InputRequiredInfo? raise Err {
  let j = @validation.parse_json(response) catch { _ => return None }
  if j is { "result": r, .. } {
    s.check_input_required_result(r)
  } else {
    None
  }
}

///|
fn MCPClient::check_input_required_result(
  s : Self,
  result : Json,
) -> InputRequiredInfo? raise Err {
  ignore(s)
  guard result is Object(r) else { return None }
  match r.get("resultType") {
    None | Some(String("complete")) => return None
    Some(String("input_required")) => ()
    Some(String(o)) =>
      raise InvalidParams("Unrecognized resultType: '" + o + "'")
    Some(_) => raise InvalidParams("resultType must be a string")
  }
  let _ = if !r.contains("inputRequests") && !r.contains("requestState") {
    raise InvalidParams(
      "input_required must contain inputRequests or requestState",
    )
  }
  let input_requests : Map[String, (String, Json)] = Map([])
  match r.get("inputRequests") {
    None => ()
    Some(Object(m)) =>
      for k, v in m {
        guard v is Object(e) && e.get("method") is Some(String(mn)) else {
          raise InvalidParams("Invalid input request '\{k}'")
        }
        let p = match e.get("params") {
          Some(Object(f)) => Json::object(f)
          None if mn == "roots/list" => {}
          _ =>
            raise InvalidParams("Input request '\{k}' requires object params")
        }
        input_requests[k] = (mn, p)
      }
    Some(_) => raise InvalidParams("inputRequests must be an object")
  }
  let request_state = match r.get("requestState") {
    None => None
    Some(String(st)) => Some(st)
    Some(_) => raise InvalidParams("requestState must be a string")
  }
  Some({ input_requests, request_state, })
}

///|
fn req_cap(ok : Bool, m : String, required : CCaps) -> Unit raise Err {
  let _ = if !ok { raise MissingRequiredClientCapability(m, required~) }
}

///|
fn[T] unwrap_res(r : Result[T, Err]) -> T raise Err {
  match r {
    Ok(v) => v
    Err(e) => raise e
  }
}

///|
fn MCPClient::fulfill_input_requests(
  s : Self,
  input_requests : Map[String, (String, Json)],
) -> MapJ raise Err {
  let responses : MapJ = Map([])
  for k, entry in input_requests {
    let (mn, params) = entry
    match mn {
      "elicitation/create" => {
        let rf = CCaps::new(elicitation=ElicitC::new(form={}))
        guard s.elicitation_handler is Some(h) else {
          raise MissingRequiredClientCapability(
            "no elicitation handler registered",
            required=rf,
          )
        }
        let req = ElicitationRequest::from_json(params)
        req_cap(
          !(req is ElicitationRequest::Url(_, ..)) ||
          (s.capabilities.elicitation is Some(c) && c.url is Some(_)),
          "URL elicitation was not advertised",
          CCaps::new(elicitation=ElicitC::new(url={})),
        )
        req_cap(
          !(req is ElicitationRequest::Form(_, ..)) ||
          (
            s.capabilities.elicitation is Some(c) &&
            (c.form is Some(_) || c.url is None)
          ),
          "Form elicitation was not advertised",
          rf,
        )
        responses[k] = invoke_elicitation(h, params)
      }
      "sampling/createMessage" => {
        guard s.sampling_handler is Some(h) else {
          raise MissingRequiredClientCapability(
            "no sampling handler registered",
            required=CCaps::new(sampling=SampC::new()),
          )
        }
        let req = @validation.check_sampling_request(params)
        let tools = req.tools is Some(_) || req.tool_choice is Some(_)
        let sc = if tools { SampC::new(tools=Map([])) } else { SampC::new() }
        req_cap(
          s.capabilities.sampling is Some(c) && (!tools || c.tools is Some(_)),
          "Sampling capability was not advertised",
          CCaps::new(sampling=sc),
        )
        let resp = sampling_result_to_json(unwrap_res(h(params)))
        @validation.check_sampling_response(params, resp)
        responses[k] = resp
      }
      "roots/list" => {
        guard s.roots_handler is Some(h) && s.capabilities.roots is Some(_) else {
          raise MissingRequiredClientCapability(
            "Roots capability was not advertised",
            required=CCaps::new(roots=RootC::new()),
          )
        }
        @validation.check_roots_request(params)
        let resp = roots_to_json(unwrap_res(h()))
        @validation.check_roots_response(resp)
        responses[k] = resp
      }
      _ => raise MethodNotFound("Unknown input request method: " + mn)
    }
  }
  responses
}

///|
fn build_retry_request(
  original : String,
  new_id : Int32,
  responses : MapJ,
  request_state : String?,
) -> String {
  let orig = @validation.parse_json(original) catch { _ => return original }
  if orig is Object(_) {
    build_retry_request_json(orig, new_id, responses, request_state).stringify()
  } else {
    original
  }
}

///|
fn build_retry_request_json(
  original : Json,
  new_id : Int32,
  responses : MapJ,
  request_state : String?,
) -> Json {
  guard original is Object(root) else { return original }
  let f = root.copy()
  let p : MapJ = if f.get("params") is Some(Object(p)) {
    p.copy()
  } else {
    Map([])
  }
  p["inputResponses"] = Json::object(responses)
  let _ = if request_state is Some(st) { p["requestState"] = Json::string(st) }
  f["params"] = Json::object(p)
  f["id"] = Json::number(new_id.to_double())
  Json::object(f)
}

///|
fn sampling_result_to_json(r : CreateMessageResult) -> Json {
  r.to_json()
}

///|
fn roots_to_json(roots : Array[Root]) -> Json {
  let arr = roots.map(r => {
    let m : MapJ = { "uri": Json::string(r.uri) }
    let _ = if r.name is Some(n) { m["name"] = Json::string(n) }
    Json::object(m)
  })
  { "roots": Json::array(arr) }
}

///|
fn extract_request_id(request : String) -> RId raise Err {
  JsonRpcRequest::from_json(@validation.parse_json(request)).id
}

///|
pub async fn MCPClient::cancel_request(
  s : Self,
  request_id : RId,
  reason? : String,
) -> Unit {
  let _ = if s.backend is Legacy(_) {
    raise Err::MethodNotFound(
      "request cancellation is not supported by the legacy fallback client",
    )
  }
  if s.request_cancellations.get(request_id.key()) is Some(cancel) {
    return cancel(reason)
  }
  match s.transport {
    AnyT::StdioClient(_) =>
      s.transport.send_notification(
        @types.cancelled_notification(request_id, reason?),
      ) catch {
        e =>
          raise Err::InternalError(
            "Failed to send cancellation: " + e.to_string(),
          )
      }
    AnyT::HttpClient(_) =>
      raise Err::InternalError(
        "No active HTTP request with this id; cancellation requires a request owned by this client",
      )
    _ =>
      raise Err::InternalError(
        "request cancellation is not supported for this transport",
      )
  }
}

///|
async fn[T] MCPClient::rpc_call(
  s : Self,
  id : Int32,
  req : Json,
  parse : (Json) -> T raise Err,
  mrtr~ : Bool = false,
  progress_token? : PTok,
) -> T {
  if s.backend is Legacy(l) {
    return parse(
      parse_jsonrpc_response(
        l.send_raw(
          apply_legacy_meta_to_request(
            req.stringify(),
            build_legacy_meta(progress_token?),
          ),
        ),
      ),
    )
  }
  let rj = if mrtr {
    s.send_mrtr_loop(StructuredRequest(req), RId::Int(id), 8)
  } else {
    parse_jsonrpc_response_decoded(
      s.send_req(StructuredRequest(req), RId::Int(id)).parsed,
    )
  }
  parse(rj)
}

///|
async fn[T] MCPClient::rpc_list(
  s : Self,
  m : String,
  cursor : String,
  parse : (Json) -> T raise Err,
) -> T {
  let id = s.next_request_id()
  s.rpc_call(id, build_list_req(id, m, s.request_meta(), cursor), parse)
}

///|
pub async fn MCPClient::discover(s : Self) -> SCaps {
  s.rpc_list("server/discover", "", rj => {
    let caps = parse_discover_capabilities(rj)
    s.server_capabilities = Some(caps)
    s.server_info = parse_server_info_from_result(rj)
    caps
  })
}

///|
pub async fn MCPClient::list_tools(
  s : Self,
  cursor~ : String = "",
) -> ListToolsResult {
  let lr = s.rpc_list("tools/list", cursor, parse_tools_list)
  let _ = if s.backend is Legacy(_) { return lr }
  let (tools, schemas) : (Array[TDef], Map[String, Array[(ArrS, String)]]) = (
    [],
    Map([]),
  )
  for t in lr.tools {
    match validate_tool_header_schema(t.input_schema) {
      Valid(es) => {
        tools.push(t)
        let _ = if es.length() > 0 { schemas[t.name] = es }
      }
      Invalid(r) =>
        println(
          "WARN: rejecting tool '" +
          t.name +
          "' due to invalid x-mcp-header schema: " +
          r,
        )
      }
    }
  let _ = if s.transport is AnyT::HttpClient(t) {
    t.set_tool_header_schemas(schemas)
  }
  { tools, next_cursor: lr.next_cursor, metadata: lr.metadata, }
}

///|
pub async fn MCPClient::call_tool(
  s : Self,
  name : String,
  arguments~ : String = "{}",
  progress_token? : PTok,
) -> CallToolResult {
  s.call_tool_json(
    name,
    arguments=parse_argument_object(arguments),
    progress_token?,
  )
}

///|
pub async fn MCPClient::call_tool_json(
  s : Self,
  name : String,
  arguments~ : Json,
  progress_token? : PTok,
) -> CallToolResult {
  let id = s.next_request_id()
  s.rpc_call(
    id,
    build_tools_call_request_json(
      id,
      name,
      s.request_meta(),
      arguments~,
      progress_token?,
    ),
    parse_call_tool,
    mrtr=true,
    progress_token?,
  )
}

///|
pub async fn MCPClient::list_resources(
  s : Self,
  cursor~ : String = "",
) -> ListResourcesResult {
  s.rpc_list("resources/list", cursor, parse_list_resources)
}

///|
pub async fn MCPClient::read_resource(
  s : Self,
  uri : String,
) -> ReadResourceResult {
  let id = s.next_request_id()
  s.rpc_call(
    id,
    build_res_read_json(id, uri, s.request_meta()),
    parse_read_resource,
    mrtr=true,
  )
}

///|
pub async fn MCPClient::list_prompts(
  s : Self,
  cursor~ : String = "",
) -> ListPromptsResult {
  s.rpc_list("prompts/list", cursor, parse_list_prompts)
}

///|
pub async fn MCPClient::get_prompt(
  s : Self,
  name : String,
  arguments~ : String = "{}",
) -> GPRes {
  let id = s.next_request_id()
  s.rpc_call(
    id,
    build_prompts_get_json(id, name, s.request_meta(), arguments~),
    parse_get_prompt,
    mrtr=true,
  )
}

///|
pub async fn MCPClient::list_resource_templates(
  s : Self,
  cursor~ : String = "",
) -> ListResourceTemplatesResult {
  s.rpc_list("resources/templates/list", cursor, parse_list_resource_templates)
}

///|
pub async fn MCPClient::complete(
  s : Self,
  ref_type~ : String,
  ref_name~ : String,
  argument_name~ : String,
  argument_value~ : String,
  context_arguments? : StrMap,
) -> CompRes {
  let r = match ref_type {
    "ref/prompt" => CompRef::prompt(ref_name)
    "ref/resource" => CompRef::resource(ref_name)
    _ => raise Err::InvalidParams("Unknown completion reference type")
  }
  s.complete_reference(r, argument_name~, argument_value~, context_arguments?)
}

///|
pub async fn MCPClient::complete_reference(
  s : Self,
  reference : CompRef,
  argument_name~ : String,
  argument_value~ : String,
  context_arguments? : StrMap,
) -> CompRes {
  let id = s.next_request_id()
  s.rpc_call(
    id,
    build_comp_json(
      id,
      s.request_meta(),
      reference,
      argument_name~,
      argument_value~,
      context_arguments?,
    ),
    parse_completion_result,
  )
}

///|
pub async fn MCPClient::close(s : Self) -> Unit {
  for cancel in s.request_cancellations.values().collect() {
    cancel(Some("client closed"))
  }
  match s.backend {
    Legacy(l) => l.close()
    Modern => s.transport.close()
  }
}

///|
fn MCPClient::with_caps(s : Self, capabilities : CCaps) -> Self {
  let request_meta_cache = build_request_meta(
    s.client_name,
    s.client_version,
    capabilities,
  )
  { ..s, capabilities, request_meta_cache, }
}

///|
pub fn MCPClient::on_sampling(
  s : Self,
  handler : SampH,
  capabilities? : SampC,
) -> Self {
  let sc = capabilities.unwrap_or(
    s.capabilities.sampling.unwrap_or(SampC::new()),
  )
  {
    ..s.with_caps({ ..s.capabilities, sampling: Some(sc), }),
    sampling_handler: Some(handler),
  }
}

///|
pub fn MCPClient::on_roots(s : Self, handler : RootsH) -> Self {
  let rc = s.capabilities.roots.unwrap_or(RootC::new())
  {
    ..s.with_caps({ ..s.capabilities, roots: Some(rc), }),
    roots_handler: Some(handler),
  }
}

///|
pub fn MCPClient::on_elicitation(
  s : Self,
  handler : ElicitH,
  capabilities? : ElicitC,
) -> Self {
  let ec = capabilities.unwrap_or(
    s.capabilities.elicitation.unwrap_or(ElicitationCapabilities::new(form={})),
  )
  {
    ..s.with_caps({ ..s.capabilities, elicitation: Some(ec), }),
    elicitation_handler: Some(handler),
  }
}

///|
pub fn MCPClient::on_notification(
  s : Self,
  handlers : NotificationHandlers,
) -> Self {
  { ..s, notification_handlers: handlers, }
}

///|
pub fn MCPClient::set_legacy_mode(s : Self, enabled : Bool) -> Self {
  s.legacy_mode = enabled
  s
}

///|
pub fn MCPClient::listen(
  s : Self,
  filter~ : ListenFilter = ListenFilter::default(),
  handler~ : (Json) -> Unit,
  group~ : TaskGroup,
) -> String raise Err {
  let _ = if s.backend is Legacy(_) {
    raise MethodNotFound(
      "subscriptions/listen is not supported by legacy MCP servers",
    )
  }
  let _ = if !s.event_loop_started {
    raise InvalidRequest(
      "event loop not started; call run(...) before listen(...)",
    )
  }
  let id = s.next_request_id()
  let req = build_sub_json(id, s.request_meta(), filter)
  let key = RId::Int(id).key()
  s.subscription_handlers[key] = handler
  group.spawn_bg(async fn() {
    defer s.subscription_handlers.remove(key)
    ignore(s.send_req(StructuredRequest(req), RId::Int(id))) catch {
      Err::Cancelled(_) => ()
      e => raise e
    }
  })
  id.to_string()
}

///|
pub async fn MCPClient::cancel_listen(
  s : Self,
  subscription_id : String,
) -> Unit {
  let p = @validation.parse_json(subscription_id) catch {
    _ => raise Err::InvalidParams("Invalid subscription id")
  }
  let id = RId::from_json(p) catch {
    _ => raise Err::InvalidParams("Invalid subscription id")
  }
  s.cancel_request(id, reason="client cancelled listen subscription")
}

///|
pub async fn MCPClient::run(s : Self, group : TaskGroup) -> Unit {
  let _ = if s.backend is Legacy(_) { return }
  s.receive_mutex.acquire()
  defer s.receive_mutex.release()
  s.event_loop_started = true
  defer {
    s.event_loop_started = false
    for cancel in s.request_cancellations.values().collect() {
      cancel(Some("client event loop stopped"))
    }
    s.close_pending_response_queues()
    s.subscription_handlers.clear()
  }
  while true {
    match s.transport.receive_decoded() {
      None => {
        s.transport.close()
        break
      }
      Some((raw, parsed)) => s.route_received_message(raw, parsed, group)
    }
  }
}

///|
fn MCPClient::dispatch_response(
  s : Self,
  raw : String,
  o : MapJ,
  parsed : Json,
) -> Unit {
  guard o.get("id") is Some(v) else { return }
  let id = RId::from_json(v) catch { _ => return }
  let key = id.key()
  if s.response_map.get(key) is Some(q) {
    ignore(q.try_put({ raw, parsed, })) catch {
      _ => ()
    }
    s.response_map.remove(key)
  }
}

///|
fn MCPClient::handle_server_request(
  s : Self,
  o : MapJ,
  group : TaskGroup,
) -> Unit {
  guard o.get("method") is Some(String(mn)) && o.get("id") is Some(iv) else {
    return
  }
  let id = RId::from_json(iv) catch { _ => return }
  let params = o.get("params").unwrap_or(Json::null())
  let t = s.transport
  let sh = s.sampling_handler
  let rh = s.roots_handler
  let eh = s.elicitation_handler
  group.spawn_bg(() => {
    let id_j = id.to_json()
    let run_h = (name : String, f_opt : (() -> Json raise Err)?) => {
      match f_opt {
        Some(f) =>
          try f() catch {
            e =>
              Json::object({
                "jsonrpc": "2.0",
                "id": id_j,
                "error": e.to_jsonrpc_error(),
              }).stringify()
          } noraise {
            r =>
              Json::object({ "jsonrpc": "2.0", "id": id_j, "result": r }).stringify()
          }
        None => jsonrpc_error_str(id_j, -32601, name + " not supported")
      }
    }
    let resp = match mn {
      "sampling/createMessage" =>
        run_h(
          "sampling",
          sh.map(h => {
            () => {
              ignore(@validation.check_sampling_request(params))
              let w = unwrap_res(h(params)).to_json()
              @validation.check_sampling_response(params, w)
              w
            }
          }),
        )
      "roots/list" =>
        run_h("roots", rh.map(h => () => roots_to_json(unwrap_res(h()))))
      "elicitation/create" =>
        run_h("elicitation", eh.map(h => () => invoke_elicitation(h, params)))
      _ => jsonrpc_error_str(id_j, -32601, "Method not found: " + mn)
    }
    t.send(resp) catch {
      _ => ()
    }
  })
}

///|
fn extract_subscription_id(params : Json?) -> String? {
  guard params
    is Some(
      { "_meta": { "io.modelcontextprotocol/subscriptionId": v, .. }, .. },
    ) else {
    return None
  }
  Some(RId::from_json(v).key()) catch {
    _ => None
  }
}

///|
fn parse_jsonrpc_response(response_str : String) -> Json raise Err {
  let j = @validation.parse_json(response_str) catch {
    _ => raise ParseError("Invalid JSON response")
  }
  parse_jsonrpc_response_decoded(j)
}

///|
fn parse_jsonrpc_response_decoded(j : Json) -> Json raise Err {
  guard j is Object(o) else {
    raise ParseError("Response must be a JSON object")
  }
  if o.get("error") is Some(v) {
    let _ = if o.contains("result") {
      raise InvalidRequest("Response must not contain both result and error")
    }
    raise Err::from_jsonrpc_error(v)
  }
  guard o.get("result") is Some(rj) else {
    raise InvalidRequest("Response missing 'result' field")
  }
  rj
}

///|
fn parse_discover_capabilities(result : Json) -> SCaps raise Err {
  guard result is Object(f) && f.get("capabilities") is Some(v) else {
    raise InvalidParams("Discovery result is missing capabilities")
  }
  SCaps::from_json(v)
}

///|
fn parse_server_info_from_result(result : Json) -> ServerInfo? {
  guard result
    is { "_meta": { "io.modelcontextprotocol/serverInfo": Object(i), .. }, .. } else {
    return None
  }
  let s_opt = (k : String) => {
    if i.get(k) is Some(String(s)) {
      Some(s)
    } else {
      None
    }
  }
  let (name, title) = (s_opt("name").unwrap_or(""), s_opt("title"))
  let version = s_opt("version").unwrap_or("")
  let description = s_opt("description")
  Some({ name, title, version, description, })
}

///|
fn[T] parse_paged_list(
  rj : Json,
  key : String,
  dec : (Json) -> T raise Err,
) -> (Array[T], String?, RMeta) raise Err {
  guard rj is Object(o) else {
    raise ParseError("Result must be a JSON object")
  }
  guard o.get(key) is Some(Array(arr)) else {
    raise InvalidRequest("Missing '" + key + "' array in result")
  }
  let nc = match o.get("nextCursor") {
    Some(String(c)) => Some(c)
    None => None
    _ => raise InvalidParams("Invalid nextCursor string")
  }
  (arr.map(dec), nc, RMeta::from_json(rj, body_fields=[key, "nextCursor"]))
}

///|
fn parse_tools_list(rj : Json) -> ListToolsResult raise Err {
  let (tools, next_cursor, metadata) = parse_paged_list(
    rj,
    "tools",
    TDef::from_json,
  )
  { tools, next_cursor, metadata, }
}

///|
fn parse_call_tool(rj : Json) -> CallToolResult raise Err {
  ToolResult::from_json(rj)
}

///|
fn parse_list_resources(rj : Json) -> ListResourcesResult raise Err {
  let (resources, next_cursor, metadata) = parse_paged_list(
    rj,
    "resources",
    ResourceDefinition::from_json,
  )
  { resources, next_cursor, metadata, }
}

///|
fn parse_read_resource(rj : Json) -> ReadResourceResult raise Err {
  let r = ResourceReadResult::from_json(rj)
  { contents: r.contents, metadata: r.metadata, }
}

///|
fn parse_list_prompts(rj : Json) -> ListPromptsResult raise Err {
  let (prompts, next_cursor, metadata) = parse_paged_list(
    rj,
    "prompts",
    PromptDefinition::from_json,
  )
  { prompts, next_cursor, metadata, }
}

///|
fn parse_get_prompt(rj : Json) -> GPRes raise Err {
  GPRes::from_json(rj)
}

///|
fn parse_list_resource_templates(
  rj : Json,
) -> ListResourceTemplatesResult raise Err {
  let (resource_templates, next_cursor, metadata) = parse_paged_list(
    rj,
    "resourceTemplates",
    j => {
      let d = ResourceTemplateDefinition::from_json(j)
      let (uri_template, name, title) = (d.uri_template, d.name, d.title)
      let description = d.description
      let mime_type = d.mime_type
      let icons = d.icons
      let metadata = d.metadata
      { uri_template, name, title, description, mime_type, icons, metadata, }
    },
  )
  { resource_templates, next_cursor, metadata, }
}

///|
fn parse_completion_result(rj : Json) -> CompRes raise Err {
  CompRes::from_json(rj)
}

///|
fn jsonrpc_error_str(id_j : Json, code : Int32, message : String) -> String {
  Json::object({
    "jsonrpc": "2.0",
    "id": id_j,
    "error": { "code": code, "message": message },
  }).stringify()
}
