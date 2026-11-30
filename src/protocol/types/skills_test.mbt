///|
fn test_skill_wire(resources : Json) -> Json {
  {
    "uri": "skill://demo/SKILL.md",
    "frontmatter": { "name": "demo", "description": "Demo", "license": "MIT" },
    "resources": resources,
    "_meta": { "com.example/extra": false },
  }
}

///|
fn test_skill_file(uri : String) -> Json {
  {
    "uri": uri,
    "digest": "sha256:ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad",
    "size": 3,
  }
}

///|
test "skills: manifest ADT preserves open metadata and dynamic entries" {
  let uri = "skill://demo/SKILL.md"
  for
    wire in [
      test_skill_wire("dynamic"),
      test_skill_wire([test_skill_file(uri)]),
    ] {
    let skill = @types.Skill::from_json(wire)
    assert_eq(skill.to_json(), wire)
  }
  let wire : Json = {
    "resultType": "complete",
    "skills": [test_skill_wire("dynamic")],
    "nextCursor": "next",
    "ttlMs": 0,
    "cacheScope": "private",
  }
  let result = @types.ListSkillsResult::from_json(wire)
  assert_eq(result.next_cursor, Some("next"))
  assert_true(result.skills[0].resources is Dynamic)
}

///|
test "skills: reject malformed and out-of-scope static manifests" {
  let uri = "skill://demo/SKILL.md"
  let valid = test_skill_file(uri)
  for
    resources in [
      Json::array([]),
      Json::array([valid, valid]),
      Json::array([valid, test_skill_file("skill://other/a")]),
      Json::array([valid, test_skill_file("skill://demo/../a")]),
      Json::array([{ "uri": uri, "digest": "sha256:bad", "size": 3 }]),
      Json::array([
        {
          "uri": uri,
          "digest": "sha256:ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad",
          "size": -1,
        },
      ]),
      Json::string("unknown"),
    ] {
    try @types.Skill::from_json(test_skill_wire(resources)) catch {
      InvalidParams(_) => ()
      e => raise e
    } noraise {
      _ => fail("Invalid skill manifest accepted")
    }
  }
}

///|
test "skills: verify text and binary against exact bytes" {
  let uri = "skill://demo/SKILL.md"
  let entry = @types.SkillResource::from_json(test_skill_file(uri))
  assert_eq(entry.verify(@types.ResourceContents::text("abc", uri~)), b"abc")
  assert_eq(entry.verify(@types.ResourceContents::blob("YWJj", uri~)), b"abc")
  assert_eq(@types.SkillResource::from_bytes(uri, b"abc"), entry)
  let invalid = [
    @types.ResourceContents::text("xyz", uri~),
    @types.ResourceContents::text("ab", uri~),
    @types.ResourceContents::text("abc", uri="skill://other/SKILL.md"),
    @types.ResourceContents::blob("!!!!", uri~),
  ]
  for content in invalid {
    try entry.verify(content) catch {
      InvalidParams(_) => ()
      e => raise e
    } noraise {
      _ => fail("Invalid skill content accepted")
    }
  }
}

///|
test "skills: held manifest rejects unlisted file and changed frontmatter" {
  let uri = "skill://demo/SKILL.md"
  let skill = @types.Skill::from_json(test_skill_wire([test_skill_file(uri)]))
  skill.check_limits()
  assert_eq(skill.resource(uri).uri, uri)
  skill.verify_frontmatter({
    "name": "demo",
    "description": "Demo",
    "license": "MIT",
  })
  try skill.resource("skill://demo/new.txt") catch {
    InvalidParams(_) => ()
    e => raise e
  } noraise {
    _ => fail("Unlisted resource accepted")
  }
  try
    skill.verify_frontmatter({ "name": "demo", "description": "Demo" })
  catch {
    InvalidParams(_) => ()
    e => raise e
  } noraise {
    _ => fail("Changed frontmatter accepted")
  }
}
