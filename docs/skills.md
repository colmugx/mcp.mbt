# Skills Extension (SEP-2640, Beta)

The modern server supports static UTF-8 skill catalogs. Register the full parsed
YAML frontmatter and the exact file text (including the original frontmatter
in SKILL.md). The SDK hashes the UTF-8 bytes and exposes each file via
resources/read. It advertises the extension only when skills and resources
are enabled.

```moonbit
let server = @mcp.MCPServer::MCPServer("demo", "1.0.0").with_skill(
  "demo",
  { "name": "demo", "description": "A demonstration skill" },
  [
    ("SKILL.md", "text/markdown", "---\nname: demo\ndescription: A demonstration skill\n---\nHello\n"),
    ("references/example.txt", "text/plain", "Example"),
  ],
)
```

After discovery, clients can call `supports_skills()`, `list_skills()` and
`get_skill(uri)`. List and get return typed `ListSkillsResult` and `GetSkillResult` values,
with `SkillManifest::Static` and `SkillManifest::Dynamic`, preserving
frontmatter, cache hints, metadata, and open fields. Read files with the existing
`read_resource(uri)` for generic reads, or `read_skill_resource(skill, uri)`
for lazy, size- and SHA-256-verified reads of static skills. Before loading
SKILL.md, parse the returned bytes with a YAML parser and call
`skill.verify_frontmatter(parsed_frontmatter)`. The host is responsible for
binding the held entry and approvals to the originating server.

Scope: static text files, single-page catalog, conventional skill:// URI
scheme. The caller must parse YAML and ensure frontmatter matches SKILL.md;
do not overwrite the registered skill resources. Binary and dynamic server registration, YAML parsing and automatic host
activation are not implemented. The client
can verify both text and base64 resource contents for static manifests. Hosts must verify all bytes and frontmatter,
scope approvals to the originating server, and obtain consent before activation
or local code execution. Do not treat remote skill content as trusted.

Specification: https://skills.extensions.modelcontextprotocol.io/specification/beta/skills

## Directory reads

Skill registration automatically exposes the root, organizational prefixes and
all intermediate directories as ordinary resources with MIME type
`inode/directory`. Supply `directories=["templates/empty"]` to `with_skill`
to expose an explicit empty directory. Directory URIs have no trailing slash.

After discovery, check `client.supports_directory_read()` and use
`client.read_resource_directory("skill://demo/templates")`. The typed result
contains direct child resource definitions and cache metadata. This registry
returns one sorted page; the client supports cursors from other servers.
Unknown directories, file URIs and invalid cursors return InvalidParams.
An ordinary `resources/read` on a directory returns an explanatory error.
Directory entries are not files and never enter the skill manifest. A live
directory read does not authorize access to a file absent from the held
manifest. Continue using `read_skill_resource(skill, uri)` for static files.
