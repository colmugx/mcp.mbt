///|
async test "skills: static catalog advertises capability and serves exact bytes" {
  let uri = "skill://demo/SKILL.md"
  let content = "---\nname: demo\ndescription: Demo skill\n---\nHello\n"
  let server = MCPServer::MCPServer("test", "1").with_skill(
    "demo",
    { "name": "demo", "description": "Demo skill" },
    [
      ("SKILL.md", "text/markdown", content),
      ("references/a.txt", "text/plain", "abc"),
    ],
  )
  assert_true(server.skills_are_enabled())
  assert_true(
    server.capabilities().extensions
    .unwrap()
    .contains("io.modelcontextprotocol/skills"),
  )
  let id = @types.RequestId::Int(1)
  let listed = @json.parse(handle_skills_list(server, id, {}))
  guard listed
    is {
      "result": {
        "skills": Array([skill]),
        "resultType": "complete",
        "ttlMs": _,
        "cacheScope": "public",
        ..
      },
      ..
    } else {
    fail("Expected one cacheable skill")
  }
  let got = @json.parse(handle_skills_get(server, id, { "uri": uri }))
  guard got is { "result": { "skill": entry, .. }, .. } else {
    fail("Expected a skill entry")
  }
  assert_eq(skill, entry)
  guard entry
    is {
      "resources": Array(
        [
          _,
          {
            "digest": "sha256:ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad",
            "size": Number(3, ..),
            ..
          },
        ],
      ),
      ..
    } else {
    fail("Expected exact manifest digest")
  }
  let read = @json.parse(
    handle_resources_read(server, @runtime.RequestContext::new(id), {
      "uri": uri,
    }),
  )
  guard read
    is {
      "result": { "contents": Array([{ "text": String(text), .. }]), .. },
      ..
    } else {
    fail("Expected readable SKILL.md")
  }
  assert_eq(text, content)
  let missing = @json.parse(
    handle_skills_get(server, id, { "uri": "skill://missing/SKILL.md" }),
  )
  guard missing is { "error": { "code": Number(-32602, ..), .. }, .. } else {
    fail("Expected InvalidParams")
  }
  assert_false(server.with_resources(enabled=false).skills_are_enabled())
}

///|
test "skills: lexical path validation" {
  for
    path in [
      "SKILL.md", "references/a-b_2.txt", ".hidden", "...", "a/.../b", "a..b", "a/b/c",
    ] {
    assert_true(valid_skill_path(path))
  }
  for
    path in [
      "", ".", "..", "../a", "a/..", "a/./b", "a/../b", "/a", "a/", "a//b", "a\\b",
      "a%2fb", "a?b", "a#b", "a\n", "a b", "中文",
    ] {
    assert_false(valid_skill_path(path))
  }
}

///|
test "skills: lexical name validation" {
  for name in ["a", "demo", "demo-2", "a-b-c", "123"] {
    assert_true(valid_skill_name(name))
  }
  for
    name in [
      "", "-a", "a-", "a--b", "Demo", "a_b", "a/b", "a\n", "aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa",
    ] {
    assert_false(valid_skill_name(name))
  }
  assert_true(
    valid_skill_name(
      "aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa",
    ),
  )
}

///|
async test "skills: public RPC dispatch and registration rejection are atomic" {
  let server = MCPServer::MCPServer("test", "1")
  let disabled = @json.parse(
    server.handle_request(capability_request("skills/list")),
  )
  assert_eq(json_get(json_get(disabled, "error"), "code"), Json::number(-32601))
  let frontmatter : Json = {
    "name": "demo",
    "description": "Demo",
    "license": "MIT",
  }
  for
    path in [
      "../escape.txt", "/absolute.txt", "x/../escape.txt", "x//a", "a%2fb",
    ] {
    try
      server.with_skill("demo", frontmatter, [
        (
          "SKILL.md", "text/markdown", "---\nname: demo\ndescription: Demo\nlicense: MIT\n---\n",
        ),
        (path, "text/plain", "bad"),
      ])
    catch {
      @types.InvalidParams(_) => ()
      e => raise e
    } noraise {
      _ => fail("Unsafe skill path accepted")
    }
    assert_true(server.resource_registry.resources.is_empty())
    assert_false(server.skills_are_enabled())
  }
  let server = server.with_skill("demo", frontmatter, [
    (
      "SKILL.md", "text/markdown", "---\nname: demo\ndescription: Demo\nlicense: MIT\n---\n",
    ),
  ])
  let result = parse_result(
    server.handle_request(capability_request("skills/list")),
  )
  guard result is { "skills": Array([{ "frontmatter": actual, .. }]), .. } else {
    fail("Missing skill via public dispatch")
  }
  assert_eq(actual, frontmatter)
  let result = parse_result(
    server.handle_request(capability_request("server/discover")),
  )
  assert_eq(json_get(result, "capabilities"), server.capabilities().to_json())
}
