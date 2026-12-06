///|
fn directory_test_request(uri : String, cursor~ : String? = None) -> String {
  let params : Map[String, Json] = {
    "_meta": valid_request_meta(),
    "uri": Json::string(uri),
  }
  let _ = if cursor is Some(value) { params.set("cursor", Json::string(value)) }
  Json::object({
    "jsonrpc": "2.0",
    "id": 1,
    "method": "resources/directory/read",
    "params": Json::object(params),
  }).stringify()
}

///|
async test "skills: directory read returns only direct children and supports empty directories" {
  let server = MCPServer::MCPServer("test", "1").with_skill(
    "acme/team/demo",
    { "name": "demo", "description": "Demo" },
    [
      ("SKILL.md", "text/markdown", "---\nname: demo\ndescription: Demo\n---\n"),
      ("templates/b.txt", "text/plain", "b"),
      ("templates/regional/a.txt", "text/plain", "a"),
      ("templates-other/a.txt", "text/plain", "a"),
    ],
    directories=["templates/empty"],
  )
  let caps = server.capabilities().extensions
    .unwrap()
    .get("io.modelcontextprotocol/skills")
  assert_eq(caps, Some({ "directoryRead": true }))
  let root = "skill://acme/team/demo"
  for
    (uri, expected) in [
      ("skill://acme", ["skill://acme/team"]),
      ("skill://acme/team", [root]),
      (
        root,
        [root + "/SKILL.md", root + "/templates", root + "/templates-other"],
      ),
      (
        root + "/templates",
        [
          root + "/templates/b.txt",
          root + "/templates/empty",
          root + "/templates/regional",
        ],
      ),
      (root + "/templates/regional", [root + "/templates/regional/a.txt"]),
      (root + "/templates/empty", []),
    ] {
    let result = @types.ReadResourceDirectoryResult::from_json(
      parse_result(server.handle_request(directory_test_request(uri))),
    )
    assert_eq(result.resources.map(fn(resource) { resource.uri }), expected)
    assert_eq(result.next_cursor, None)
    assert_eq(result.metadata.result_type, Some("complete"))
    assert_eq(result.metadata.cache_scope, Some(@types.CacheScope::Public))
  }
  let directory = server.resource_registry.read_directory(root + "/templates")
  assert_eq(directory[0].mime_type, Some("text/plain"))
  assert_eq(directory[1].mime_type, Some("inode/directory"))
  assert_eq(directory[2].mime_type, Some("inode/directory"))
  let skill = server.skill_entries.get(root + "/SKILL.md").unwrap()
  guard skill.resources is @types.SkillManifest::Static(entries) else {
    fail("Expected static manifest")
  }
  assert_eq(entries.length(), 4)
  for
    uri in [
      root + "/",
      root + "/SKILL.md",
      root + "/missing",
      root + "/templates/../templates",
    ] {
    let response = @json.parse(
      server.handle_request(directory_test_request(uri)),
    )
    assert_eq(
      json_get(json_get(response, "error"), "code"),
      Json::number(-32602),
    )
  }
  let response = @json.parse(
    server.handle_request(directory_test_request(root, cursor=Some("bad"))),
  )
  assert_eq(json_get(json_get(response, "error"), "code"), Json::number(-32602))
  let disabled = server.with_resources(enabled=false)
  let response = @json.parse(
    disabled.handle_request(directory_test_request(root)),
  )
  assert_eq(json_get(json_get(response, "error"), "code"), Json::number(-32601))
}

///|
test "skills: reject file-directory collisions before registry mutation" {
  let server = MCPServer::MCPServer("test", "1")
  try
    server.with_skill("demo", { "name": "demo", "description": "Demo" }, [
      ("SKILL.md", "text/markdown", "---\nname: demo\ndescription: Demo\n---\n"),
      ("templates", "text/plain", "file"),
      ("templates/a.txt", "text/plain", "child"),
    ])
  catch {
    @types.InvalidParams(_) => ()
    e => raise e
  } noraise {
    _ => fail("File-directory collision accepted")
  }
  assert_true(server.resource_registry.resources.is_empty())
  assert_true(server.skill_entries.is_empty())
}
