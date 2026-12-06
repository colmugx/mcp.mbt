///|
fn S::skills_are_enabled(s : Self) -> Bool {
  s.resources_are_enabled() && !s.skill_entries.is_empty()
}

///|
fn valid_skill_path(p : String) -> Bool {
  lexmatch p {
    re"^([A-Za-z0-9_.\-]+/)*[.]{1,2}(/[A-Za-z0-9_.\-]+)*$" => false
    re"^[A-Za-z0-9_.\-]+(/[A-Za-z0-9_.\-]+)*$" => true
    _ => false
  }
}

///|
fn valid_skill_name(n : String) -> Bool {
  n.length() <= 64 && n =~ re"^[a-z0-9]+(-[a-z0-9]+)*$"
}

///|
pub fn S::with_skill(
  s : Self,
  skill_path : String,
  frontmatter : Json,
  files : Array[(String, String, String)],
  directories~ : Array[String] = [],
) -> Self raise Err {
  guard frontmatter is { "name": String(name), "description": String(desc), .. } else {
    raise @types.InvalidParams(
      "Skill frontmatter requires name and description",
    )
  }
  let _ = if !valid_skill_name(name) ||
    desc == "" ||
    desc.length() > 1024 ||
    !valid_skill_path(skill_path) ||
    !(skill_path == name || skill_path.has_suffix("/" + name)) {
    raise @types.InvalidParams("Invalid skill name, path or description")
  }
  let _ = if files.length() > 512 || directories.length() > 512 {
    raise @types.InvalidParams("Skill exceeds 512 files")
  }
  let root = "skill://" + skill_path + "/"
  let uri = root + "SKILL.md"
  let _ = if s.skill_entries.contains(uri) {
    raise @types.InvalidParams("Skill already registered: " + uri)
  }
  let dir_defs : Map[String, ResourceDefinition] = Map([])
  collect_skill_directories(skill_path[:], "skill://", dir_defs)
  for p in directories {
    guard valid_skill_path(p) else {
      raise @types.InvalidParams("Invalid skill directory: " + p)
    }
    collect_skill_directories(p[:], root, dir_defs)
  }
  let (manifest, seen) : (Array[Json], Map[String, Unit]) = ([], Map([]))
  let mut tot = 0
  for item in files {
    let (p, mt, text) = item
    let f_uri = root + p
    let _ = if !valid_skill_path(p) ||
      seen.contains(p) ||
      s.resource_registry.resources.contains(f_uri) {
      raise @types.InvalidParams("Invalid or duplicate skill file: " + p)
    }
    guard mt != "inode/directory" else {
      raise @types.InvalidParams("Skill file cannot have directory MIME type")
    }
    lexmatch p {
      (re"/[^/]+$", before=par) =>
        collect_skill_directories(par, root, dir_defs)
      _ => ()
    }
    seen[p] = ()
    let bs = @utf8.encode(text)
    let _ = if bs.length() > 16777216 - tot {
      raise @types.InvalidParams("Skill exceeds 16 MiB")
    }
    tot += bs.length()
    manifest.push(SkillResource::from_bytes(f_uri, bs).to_json())
  }
  let _ = if !seen.contains("SKILL.md") {
    raise @types.InvalidParams("Skill requires SKILL.md")
  }
  for item in files {
    let _ = if dir_defs.contains(root + item.0) {
      raise @types.InvalidParams(
        "File conflicts with skill directory: " + item.0,
      )
    }
  }
  for d_uri, _ in dir_defs {
    let _ = if s.resource_registry.resources.get(d_uri) is Some(ex) &&
      ex.definition.mime_type != Some("inode/directory") {
      raise @types.InvalidParams(
        "Directory conflicts with existing resource: " + d_uri,
      )
    }
  }
  let entry = Skill::from_json({
    "uri": uri,
    "frontmatter": frontmatter,
    "resources": Json::array(manifest),
  })
  for d_uri, def in dir_defs {
    if !s.resource_registry.resources.contains(d_uri) {
      ignore(
        s.resource_definition(def, (_, _) => {
          Err(@types.InvalidParams("Use resources/directory/read for " + d_uri))
        }),
      )
    }
  }
  for item in files {
    let (p, mt, text) = item
    let f_uri = root + p
    let fnm = if p == "SKILL.md" { name } else { p }
    let fds = if p == "SKILL.md" { desc } else { "" }
    let fmt = if p == "SKILL.md" { "text/markdown" } else { mt }
    ignore(
      s.resource(f_uri, fnm, fds, fmt, _ => {
        Ok(ResourceReadResult::text(text, uri=f_uri, mime_type=fmt))
      }),
    )
  }
  s.skill_entries[uri] = entry
  s
}

///|
fn handle_skills_list(server : S, id : RId, params : Json) -> String {
  guard params is Object(f) else {
    return jsonrpc_error_str(id, -32602, "Expected object params")
  }
  let _ = if f.contains("cursor") {
    return jsonrpc_error_str(id, -32602, "Invalid skills/list cursor")
  }
  let es = server.skill_entries.to_array()
  es.sort_by((a, b) => a.0.compare(b.0))
  pub_list(server, id, "skills", es.map(e => e.1.to_json()))
}

///|
fn handle_skills_get(server : S, id : RId, params : Json) -> String {
  guard extract_json_string(params, "uri") is Some(uri) else {
    return jsonrpc_error_str(id, -32602, "Missing 'uri' parameter")
  }
  match server.skill_entries.get(uri) {
    Some(sk) =>
      jsonrpc_cacheable_success_str(
        server,
        id,
        { "skill": sk.to_json() },
        60000,
        "public",
      )
    None => jsonrpc_error_str(id, -32602, "No skill is served at " + uri)
  }
}
