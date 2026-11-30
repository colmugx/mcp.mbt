///|
/// Whether discovery advertised the Skills extension.
pub fn MCPClient::supports_skills(self : MCPClient) -> Bool {
  match self.server_capabilities {
    Some(capabilities) =>
      match capabilities.extensions {
        Some(extensions) =>
          extensions.contains("io.modelcontextprotocol/skills")
        None => false
      }
    None => false
  }
}

///|
async fn MCPClient::send_skill_request(
  self : MCPClient,
  method_name : String,
  params : Map[String, Json],
) -> Json {
  if self.backend is Legacy(_) || !self.supports_skills() {
    raise @types.MethodNotFound(
      "Server has not advertised the Skills extension",
    )
  }
  let id = self.next_request_id()
  params.set("_meta", self.request_meta())
  let request : Json = {
    "jsonrpc": "2.0",
    "id": id,
    "method": method_name,
    "params": Json::object(params),
  }
  parse_jsonrpc_response_decoded(
    self.send_request_decoded_json(request, @types.RequestId::Int(id)).parsed,
  )
}

///|
/// Decode a complete result, including manifest, metadata and next cursor.
/// Skill content remains untrusted; this API does not activate skills.
pub async fn MCPClient::list_skills(
  self : MCPClient,
  cursor~ : String = "",
) -> @types.ListSkillsResult {
  let params : Map[String, Json] = Map([])
  if cursor != "" {
    params.set("cursor", Json::string(cursor))
  }
  @types.ListSkillsResult::from_json(
    self.send_skill_request("skills/list", params),
  )
}

///|
/// Retrieve a skill entry by its SKILL.md URI, retaining open fields and result metadata.
pub async fn MCPClient::get_skill(
  self : MCPClient,
  uri : String,
) -> @types.GetSkillResult {
  let result = @types.GetSkillResult::from_json(
    self.send_skill_request("skills/get", { "uri": Json::string(uri) }),
  )
  guard result.skill.uri == uri else {
    raise @types.InvalidParams("skills/get returned a different URI")
  }
  result
}

///|
/// Read exactly one file on demand, verifying it against the held static
/// manifest. No automatic activation, consent, filesystem writes or prefetch.
pub async fn MCPClient::read_skill_resource(
  self : MCPClient,
  skill : @types.Skill,
  uri : String,
) -> Bytes {
  skill.check_limits()
  let entry = skill.resource(uri)
  let result = self.read_resource(uri)
  guard result.contents is [content] else {
    raise @types.InvalidParams("Expected exactly one skill resource content")
  }
  entry.verify(content)
}

///|
/// Directory reads are gated independently of the mandatory Skills methods.
pub fn MCPClient::supports_directory_read(self : MCPClient) -> Bool {
  match self.server_capabilities {
    Some(capabilities) =>
      match capabilities.extensions {
        Some(extensions) =>
          extensions.get("io.modelcontextprotocol/skills")
          is Some({ "directoryRead": True, .. })
        None => false
      }
    None => false
  }
}

///|
/// Read a live directory listing. It does not extend a held skill manifest.
pub async fn MCPClient::read_resource_directory(
  self : MCPClient,
  uri : String,
  cursor~ : String = "",
) -> @types.ReadResourceDirectoryResult {
  guard self.supports_directory_read() else {
    raise @types.MethodNotFound("Server has not advertised directoryRead")
  }
  let params : Map[String, Json] = { "uri": Json::string(uri) }
  if cursor != "" {
    params.set("cursor", Json::string(cursor))
  }
  @types.ReadResourceDirectoryResult::from_json(
    self.send_skill_request("resources/directory/read", params),
  )
}
