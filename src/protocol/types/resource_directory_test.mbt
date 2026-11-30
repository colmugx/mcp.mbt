///|
test "skills: directory wire codec preserves pagination and resource metadata" {
  let wire : Json = {
    "resultType": "complete",
    "resources": [
      {
        "uri": "skill://demo/templates",
        "name": "templates",
        "mimeType": "inode/directory",
      },
      {
        "uri": "skill://demo/SKILL.md",
        "name": "demo",
        "mimeType": "text/markdown",
        "_meta": { "example": true },
      },
    ],
    "nextCursor": "page-2",
    "ttlMs": 60000,
    "cacheScope": "private",
    "example": false,
  }
  let result = @types.ReadResourceDirectoryResult::from_json(wire)
  assert_eq(result.next_cursor, Some("page-2"))
  assert_eq(result.resources[0].mime_type, Some("inode/directory"))
  assert_eq(result.to_json(), wire)
  for
    invalid in [
      Json::object({
        "resultType": "complete",
        "resources": [],
        "cacheScope": "private",
      }),
      Json::object({
        "resultType": "complete",
        "resources": [],
        "ttlMs": 0,
        "cacheScope": "private",
        "nextCursor": false,
      }),
      Json::object({
        "resultType": "complete",
        "resources": [{ "uri": "skill://demo/file" }],
        "ttlMs": 0,
        "cacheScope": "private",
      }),
    ] {
    try @types.ReadResourceDirectoryResult::from_json(invalid) catch {
      @types.InvalidParams(_) => ()
      e => raise e
    } noraise {
      _ => fail("Invalid directory result accepted")
    }
  }
}
