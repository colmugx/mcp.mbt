///|
fn MCPServer::skills_are_enabled(self : MCPServer) -> Bool {
  self.resources_are_enabled() && !self.skill_entries.is_empty()
}

///|
fn valid_skill_path(path : String) -> Bool {
  let mut segment = ""
  for c in path {
    if c == '/' {
      if segment == "" || segment == "." || segment == ".." {
        return false
      }
      segment = ""
    } else {
      if !((c >= 'a' && c <= 'z') || (c >= 'A' && c <= 'Z') ||
        (c >= '0' && c <= '9') || c == '-' || c == '_' || c == '.') {
        return false
      }
      segment = segment + c.to_string()
    }
  }
  segment != "" && segment != "." && segment != ".."
}

///|
fn valid_skill_name(name : String) -> Bool {
  if name == "" || name.length() > 64 || name.has_prefix("-") || name.has_suffix("-") {
    return false
  }
  let mut previous_dash = false
  for c in name {
    if !((c >= 'a' && c <= 'z') || (c >= '0' && c <= '9') || c == '-') {
      return false
    }
    if c == '-' && previous_dash {
      return false
    }
    previous_dash = c == '-'
  }
  true
}

///|
/// Publish a static, UTF-8 skill under skill://<skill_path>/SKILL.md.
/// Each file tuple is (relative path, MIME type, text). The caller supplies
/// the complete parsed SKILL.md YAML frontmatter as JSON, unchanged.
/// The exact UTF-8 bytes served by resources/read are hashed for the manifest.
pub fn MCPServer::with_skill(
  self : MCPServer,
  skill_path : String,
  frontmatter : Json,
  files : Array[(String, String, String)],
) -> MCPServer raise @types.MCPError {
  guard frontmatter is { "name": String(name), "description": String(description), .. } else {
    raise @types.InvalidParams("Skill frontmatter requires name and description")
  }
  if !valid_skill_name(name) || description == "" ||
    !valid_skill_path(skill_path) ||
    !(skill_path == name || skill_path.has_suffix("/" + name)) {
    raise @types.InvalidParams("Invalid skill name, path or description")
  }
  if files.length() > 512 {
    raise @types.InvalidParams("Skill exceeds 512 files")
  }
  let root = "skill://" + skill_path + "/"
  let uri = root + "SKILL.md"
  if self.skill_entries.contains(uri) {
    raise @types.InvalidParams("Skill already registered: " + uri)
  }
  let manifest : Array[Json] = []
  let seen : Map[String, Unit] = {}
  let mut total = 0
  for (path, _mime_type, text) in files {
    let file_uri = root + path
    if !valid_skill_path(path) || seen.contains(path) ||
      self.resource_registry.resources.contains(file_uri) {
      raise @types.InvalidParams("Invalid or duplicate skill file: " + path)
    }
    seen.set(path, ())
    let bytes = @utf8.encode(text)
    if bytes.length() > 16777216 - total {
      raise @types.InvalidParams("Skill exceeds 16 MiB")
    }
    total = total + bytes.length()
    let digest = "sha256:" + @mooncry.bytes_to_hex(@mooncry.sha256(bytes))
    manifest.push({
      "uri": file_uri,
      "digest": digest,
      "size": bytes.length(),
    })
  }
  if !seen.contains("SKILL.md") {
    raise @types.InvalidParams("Skill requires SKILL.md")
  }
  // Validate all files before mutating either registry.
  for (path, mime_type, text) in files {
    let file_uri = root + path
    let file_name = if path == "SKILL.md" { name } else { path }
    let file_description = if path == "SKILL.md" { description } else { "" }
    let mime_type = if path == "SKILL.md" { "text/markdown" } else { mime_type }
    ignore(self.resource(file_uri, file_name, file_description, mime_type, _context => {
      Ok(@types.ResourceReadResult::text(text, uri=file_uri, mime_type~))
    }))
  }
  self.skill_entries.set(uri, {
    "uri": uri,
    "frontmatter": frontmatter,
    "resources": Json::array(manifest),
  })
  self
}

///|
fn handle_skills_list(
  server : MCPServer,
  id : @types.RequestId,
  params : Json,
) -> String {
  guard params is Object(fields) else {
    return jsonrpc_error_str(id, -32602, "Expected object params")
  }
  // The static registry returns the entire catalog in one page.
  if fields.contains("cursor") {
    return jsonrpc_error_str(id, -32602, "Invalid skills/list cursor")
  }
  let entries = server.skill_entries.to_array()
  entries.sort_by(fn(a, b) { a.0.compare(b.0) })
  jsonrpc_cacheable_success_str(
    server, id, { "skills": Json::array(entries.map(fn(entry) { entry.1 })) },
    60000, "public",
  )
}

///|
fn handle_skills_get(
  server : MCPServer,
  id : @types.RequestId,
  params : Json,
) -> String {
  guard extract_json_string(params, "uri") is Some(uri) else {
    return jsonrpc_error_str(id, -32602, "Missing 'uri' parameter")
  }
  match server.skill_entries.get(uri) {
    Some(skill) => jsonrpc_cacheable_success_str(server, id, { "skill": skill }, 60000, "public")
    None => jsonrpc_error_str(id, -32602, "No skill is served at " + uri)
  }
}
