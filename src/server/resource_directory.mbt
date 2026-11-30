///|
fn collect_skill_directories(
  path : StringView,
  prefix : String,
  definitions : Map[String, @types.ResourceDefinition],
) -> Unit {
  lexmatch path {
    (re"^[^/]+" as segment, after=rest) => {
      let name = segment.to_owned()
      let uri = prefix + name
      definitions.set(
        uri,
        @types.ResourceDefinition::new(uri, name, mime_type="inode/directory"),
      )
      if rest.length() > 0 {
        collect_skill_directories(rest[1:], uri + "/", definitions)
      }
    }
    _ => ()
  }
}

///|
fn ResourceRegistry::read_directory(
  self : ResourceRegistry,
  uri : String,
) -> Array[@types.ResourceDefinition] raise @types.MCPError {
  guard !uri.has_suffix("/") &&
    self.resources.get(uri) is Some(entry) &&
    entry.definition.mime_type == Some("inode/directory") else {
    raise @types.InvalidParams(uri + " is not a directory resource")
  }
  let prefix = uri + "/"
  let children : Array[@types.ResourceDefinition] = []
  for _, child in self.resources {
    let definition = child.definition
    if definition.uri.has_prefix(prefix) &&
      definition.uri[prefix.length():] =~ re"^[^/]+$" {
      children.push(definition)
    }
  }
  children.sort_by(fn(a, b) { a.uri.compare(b.uri) })
  children
}

///|
fn handle_resource_directory_read(
  server : MCPServer,
  id : @types.RequestId,
  params : Json,
) -> String {
  guard params is Object(fields) && fields.get("uri") is Some(String(uri)) else {
    return jsonrpc_error_str(id, -32602, "Missing or invalid 'uri' parameter")
  }
  // Like resources/list, the in-memory registry returns a single page.
  if fields.contains("cursor") {
    return jsonrpc_error_str(
      id, -32602, "Invalid resources/directory/read cursor",
    )
  }
  let children = server.resource_registry.read_directory(uri) catch {
    error => return jsonrpc_error_from(id, error)
  }
  jsonrpc_cacheable_success_str(
    server,
    id,
    {
      "resources": Json::array(children.map(@types.ResourceDefinition::to_json)),
    },
    60000,
    "public",
  )
}
