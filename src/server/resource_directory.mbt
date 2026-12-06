///|
fn collect_skill_directories(
  path : StringView,
  prefix : String,
  defs : Map[String, ResourceDefinition],
) -> Unit {
  lexmatch path {
    (re"^[^/]+" as seg, after=rest) => {
      let name = seg.to_owned()
      let uri = prefix + name
      defs[uri] = ResourceDefinition::new(
        uri,
        name,
        mime_type="inode/directory",
      )
      let _ = if rest.length() > 0 {
        collect_skill_directories(rest[1:], uri + "/", defs)
      }
    }
    _ => ()
  }
}

///|
fn ResourceRegistry::read_directory(
  s : Self,
  uri : String,
) -> Array[ResourceDefinition] raise Err {
  guard !uri.has_suffix("/") &&
    s.resources.get(uri) is Some(e) &&
    e.definition.mime_type == Some("inode/directory") else {
    raise @types.InvalidParams(uri + " is not a directory resource")
  }
  let (pfx, out) : (String, Array[ResourceDefinition]) = (uri + "/", [])
  for _, ch in s.resources {
    let d = ch.definition
    let _ = if d.uri.has_prefix(pfx) && d.uri[pfx.length():] =~ re"^[^/]+$" {
      out.push(d)
    }
  }
  out.sort_by((a, b) => a.uri.compare(b.uri))
  out
}

///|
fn handle_resource_directory_read(
  server : S,
  id : RId,
  params : Json,
) -> String {
  guard params is Object(f) && f.get("uri") is Some(String(uri)) else {
    return jsonrpc_error_str(id, -32602, "Missing or invalid 'uri' parameter")
  }
  let _ = if f.contains("cursor") {
    return jsonrpc_error_str(
      id, -32602, "Invalid resources/directory/read cursor",
    )
  }
  let ch = server.resource_registry.read_directory(uri) catch {
    e => return jsonrpc_error_from(id, e)
  }
  pub_list(server, id, "resources", ch.map(ResourceDefinition::to_json))
}
