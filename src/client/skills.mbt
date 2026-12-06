///|
pub fn MCPClient::supports_skills(s : Self) -> Bool {
  s.server_capabilities is Some({ extensions: Some(e), .. }) &&
  e.contains("io.modelcontextprotocol/skills")
}

///|
async fn MCPClient::send_skill_request(s : Self, m : String, p : MapJ) -> Json {
  let _ = if s.backend is Legacy(_) || !s.supports_skills() {
    raise Err::MethodNotFound("Server has not advertised the Skills extension")
  }
  let id = s.next_request_id()
  p["_meta"] = s.request_meta()
  let req : Json = {
    "jsonrpc": "2.0",
    "id": id,
    "method": m,
    "params": Json::object(p),
  }
  parse_jsonrpc_response_decoded(
    s.send_req(StructuredRequest(req), RId::Int(id)).parsed,
  )
}

///|
pub async fn MCPClient::list_skills(
  s : Self,
  cursor~ : String = "",
) -> ListSkillsResult {
  let p : MapJ = Map([])
  let _ = if cursor != "" { p["cursor"] = Json::string(cursor) }
  ListSkillsResult::from_json(s.send_skill_request("skills/list", p))
}

///|
pub async fn MCPClient::get_skill(s : Self, uri : String) -> GetSkillResult {
  let r = GetSkillResult::from_json(
    s.send_skill_request("skills/get", { "uri": Json::string(uri) }),
  )
  guard r.skill.uri == uri else {
    raise Err::InvalidParams("skills/get returned a different URI")
  }
  r
}

///|
pub async fn MCPClient::read_skill_resource(
  s : Self,
  skill : Skill,
  uri : String,
) -> Bytes {
  skill.check_limits()
  let (e, r) = (skill.resource(uri), s.read_resource(uri))
  guard r.contents is [c] else {
    raise Err::InvalidParams("Expected exactly one skill resource content")
  }
  e.verify(c)
}

///|
pub fn MCPClient::supports_directory_read(s : Self) -> Bool {
  s.server_capabilities is Some({ extensions: Some(e), .. }) &&
  e.get("io.modelcontextprotocol/skills") is Some({ "directoryRead": True, .. })
}

///|
pub async fn MCPClient::read_resource_directory(
  s : Self,
  uri : String,
  cursor~ : String = "",
) -> ReadResourceDirectoryResult {
  guard s.supports_directory_read() else {
    raise Err::MethodNotFound("Server has not advertised directoryRead")
  }
  let p : MapJ = { "uri": Json::string(uri) }
  let _ = if cursor != "" { p["cursor"] = Json::string(cursor) }
  ReadResourceDirectoryResult::from_json(
    s.send_skill_request("resources/directory/read", p),
  )
}
