///|
async test "skills: static catalog advertises capability and serves exact bytes" {
  let uri = "skill://demo/SKILL.md"
  let content = "---\nname: demo\ndescription: Demo skill\n---\nHello\n"
  let server = MCPServer::MCPServer("test", "1").with_skill(
    "demo",
    { "name": "demo", "description": "Demo skill" },
    [("SKILL.md", "text/markdown", content), ("references/a.txt", "text/plain", "abc")],
  )
  assert_true(server.skills_are_enabled())
  assert_true(server.capabilities().extensions.unwrap().contains("io.modelcontextprotocol/skills"))
  let id = @types.RequestId::Int(1)
  let listed = @json.parse(handle_skills_list(server, id, {}))
  guard listed is { "result": { "skills": Array([skill]), "resultType": "complete", "ttlMs": _, "cacheScope": "public", .. }, .. } else {
    fail("Expected one cacheable skill")
  }
  let got = @json.parse(handle_skills_get(server, id, { "uri": uri }))
  guard got is { "result": { "skill": entry, .. }, .. } else {
    fail("Expected a skill entry")
  }
  assert_eq(skill, entry)
  guard entry is { "resources": Array([_, { "digest": "sha256:ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad", "size": Number(3, ..), .. }]), .. } else {
    fail("Expected exact manifest digest")
  }
  let read = @json.parse(handle_resources_read(
    server, @runtime.RequestContext::new(id), { "uri": uri },
  ))
  guard read is { "result": { "contents": Array([{ "text": String(text), .. }]), .. }, .. } else {
    fail("Expected readable SKILL.md")
  }
  assert_eq(text, content)
  let missing = @json.parse(handle_skills_get(server, id, { "uri": "skill://missing/SKILL.md" }))
  guard missing is { "error": { "code": Number(-32602, ..), .. }, .. } else {
    fail("Expected InvalidParams")
  }
  assert_false(server.with_resources(enabled=false).skills_are_enabled())
}
