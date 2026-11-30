///|
#derive(Debug, Eq)
pub(all) struct SkillResource {
  uri : String
  digest : String
  size : JsonInteger
  extra_fields : Map[String, Json]
}

///|
#derive(Debug, Eq)
pub(all) enum SkillManifest {
  Static(Array[SkillResource])
  Dynamic
}

///|
#derive(Debug, Eq)
pub(all) struct Skill {
  uri : String
  frontmatter : Map[String, Json]
  resources : SkillManifest
  meta : Map[String, Json]?
  extra_fields : Map[String, Json]
}

///|
#derive(Debug, Eq)
pub(all) struct ListSkillsResult {
  skills : Array[Skill]
  next_cursor : String?
  metadata : ResultMetadata
}

///|
#derive(Debug, Eq)
pub(all) struct GetSkillResult {
  skill : Skill
  metadata : ResultMetadata
}

///|
pub fn SkillResource::from_json(value : Json) -> SkillResource raise MCPError {
  let fields = wire_object(value)
  let uri = wire_string(fields, "uri")
  let digest = wire_string(fields, "digest")
  let size = wire_integer(fields, "size")
  guard digest =~ re"^sha256:[0-9a-f]{64}$" && size.is_nonnegative() else {
    raise InvalidParams("Invalid skill resource digest or size")
  }
  {
    uri,
    digest,
    size,
    extra_fields: wire_extensions(fields, ["uri", "digest", "size"]),
  }
}

///|
pub impl ToJson for SkillResource with fn to_json(self) {
  let fields = wire_extensions(self.extra_fields, ["uri", "digest", "size"])
  fields.set("uri", Json::string(self.uri))
  fields.set("digest", Json::string(self.digest))
  fields.set("size", self.size.to_json())
  Json::object(fields)
}

///|
pub fn Skill::from_json(value : Json) -> Skill raise MCPError {
  let fields = wire_object(value)
  let uri = wire_string(fields, "uri")
  guard fields.get("frontmatter") is Some(Object(frontmatter)) else {
    raise InvalidParams("Missing skill frontmatter")
  }
  let name = wire_string(frontmatter, "name")
  let description = wire_string(frontmatter, "description")
  guard name.length() <= 64 &&
    name =~ re"^[a-z0-9]+(-[a-z0-9]+)*$" &&
    description.length() > 0 &&
    description.length() <= 1024 &&
    uri.has_suffix("/" + name + "/SKILL.md") else {
    raise InvalidParams("Invalid skill name, description or URI")
  }
  let resources = match fields.get("resources") {
    Some(String("dynamic")) => SkillManifest::Dynamic
    Some(Array(values)) => {
      let entries = values.map(SkillResource::from_json)
      let seen : Map[String, Unit] = Map([])
      let root = uri[:uri.length() - 8].to_owned()
      for entry in entries {
        if seen.contains(entry.uri) || !entry.uri.has_prefix(root) {
          raise InvalidParams("Duplicate or out-of-scope skill resource")
        }
        let relative = entry.uri[root.length():].to_owned()
        guard relative != "" &&
          !(relative =~ re"(^|.*/)[.]{1,2}(/.*|$)") &&
          !(relative =~ re"[\\?#]") &&
          !relative.has_prefix("/") &&
          !relative.has_suffix("/") &&
          !relative.contains("//") else {
          raise InvalidParams("Unsafe skill resource URI")
        }
        seen.set(entry.uri, ())
      }
      guard seen.contains(uri) else {
        raise InvalidParams("Skill manifest must include SKILL.md")
      }
      SkillManifest::Static(entries)
    }
    _ => raise InvalidParams("Invalid skill manifest")
  }
  {
    uri,
    frontmatter: frontmatter.copy(),
    resources,
    meta: wire_optional_object(fields, "_meta"),
    extra_fields: wire_extensions(fields, [
      "uri", "frontmatter", "resources", "_meta",
    ]),
  }
}

///|
pub impl ToJson for Skill with fn to_json(self) {
  let fields = wire_extensions(self.extra_fields, [
    "uri", "frontmatter", "resources", "_meta",
  ])
  fields.set("uri", Json::string(self.uri))
  fields.set("frontmatter", Json::object(self.frontmatter.copy()))
  fields.set(
    "resources",
    match self.resources {
      Static(entries) => Json::array(entries.map(SkillResource::to_json))
      Dynamic => Json::string("dynamic")
    },
  )
  wire_put_meta(fields, self.meta)
  Json::object(fields)
}

///|
fn skill_result_metadata(
  value : Json,
  body_fields : Array[String],
) -> ResultMetadata raise MCPError {
  let metadata = ResultMetadata::from_json(value, body_fields~)
  guard metadata.result_type == Some("complete") &&
    metadata.ttl_ms is Some(_) &&
    metadata.cache_scope is Some(_) else {
    raise InvalidParams("Skill result requires complete, ttlMs and cacheScope")
  }
  metadata
}

///|
pub fn ListSkillsResult::from_json(
  value : Json,
) -> ListSkillsResult raise MCPError {
  let fields = wire_object(value)
  guard fields.get("skills") is Some(Array(skills)) else {
    raise InvalidParams("Missing skills array")
  }
  {
    skills: skills.map(Skill::from_json),
    next_cursor: wire_optional_string(fields, "nextCursor"),
    metadata: skill_result_metadata(value, ["skills", "nextCursor"]),
  }
}

///|
pub fn GetSkillResult::from_json(value : Json) -> GetSkillResult raise MCPError {
  let fields = wire_object(value)
  guard fields.get("skill") is Some(skill) else {
    raise InvalidParams("Missing skill entry")
  }
  {
    skill: Skill::from_json(skill),
    metadata: skill_result_metadata(value, ["skill"]),
  }
}

///|
pub extend SkillResource with ToJson::{to_json}

///|
pub extend Skill with ToJson::{to_json}

///|
pub extend SkillResource with Eq::{equal, not_equal}

///|
pub extend SkillManifest with Eq::{equal, not_equal}

///|
pub extend Skill with Eq::{equal, not_equal}

///|
pub extend ListSkillsResult with Eq::{equal, not_equal}

///|
pub extend GetSkillResult with Eq::{equal, not_equal}

///|
pub extend SkillResource with Debug::{to_repr}

///|
pub extend SkillManifest with Debug::{to_repr}

///|
pub extend Skill with Debug::{to_repr}

///|
pub extend ListSkillsResult with Debug::{to_repr}

///|
pub extend GetSkillResult with Debug::{to_repr}

///|
/// Construct a manifest entry from the same bytes that resources/read serves.
pub fn SkillResource::from_bytes(uri : String, bytes : Bytes) -> SkillResource {
  {
    uri,
    digest: "sha256:" + @mooncry.bytes_to_hex(@mooncry.sha256(bytes)),
    size: JsonInteger::from_int(bytes.length()),
    extra_fields: Map([]),
  }
}

///|
/// Verify a single resource read against this manifest entry.
/// A matching digest establishes consistency, not trust in the origin.
pub fn SkillResource::verify(
  self : SkillResource,
  content : ResourceContents,
) -> Bytes raise MCPError {
  guard content.uri == self.uri else {
    raise InvalidParams("Skill resource URI mismatch")
  }
  let bytes = match content.data {
    Text(text) => {
      guard !content.extensions.contains("blob") else {
        raise InvalidParams("Ambiguous skill resource content")
      }
      @utf8.encode(text)
    }
    Blob(blob) =>
      @base64.std_decode2bytes(blob) catch {
        _ => raise InvalidParams("Invalid base64 skill resource")
      }
  }
  guard self.size == JsonInteger::from_int(bytes.length()) else {
    raise InvalidParams("Skill resource size mismatch: " + self.uri)
  }
  guard self.digest == "sha256:" + @mooncry.bytes_to_hex(@mooncry.sha256(bytes)) else {
    raise InvalidParams("Skill resource digest mismatch: " + self.uri)
  }
  bytes
}

///|
/// Resolve a URI against the held manifest, never against a fresh listing.
pub fn Skill::resource(
  self : Skill,
  uri : String,
) -> SkillResource raise MCPError {
  match self.resources {
    Dynamic => raise InvalidParams("Dynamic skill has no verifiable manifest")
    Static(entries) => {
      for entry in entries {
        if entry.uri == uri {
          return entry
        }
      }
      raise InvalidParams("Unlisted skill resource: " + uri)
    }
  }
}

///|
/// Bound a static skill before any file reads.
pub fn Skill::check_limits(self : Skill) -> Unit raise MCPError {
  guard self.resources is Static(entries) else {
    raise InvalidParams("Dynamic skill has no verifiable manifest")
  }
  guard entries.length() <= 512 else {
    raise InvalidParams("Skill exceeds 512 files")
  }
  let mut remaining = 16777216
  for entry in entries {
    guard entry.size.as_int() is Some(size) && size >= 0 && size <= remaining else {
      raise InvalidParams("Skill exceeds 16 MiB")
    }
    remaining = remaining - size
  }
}

///|
/// Validate already-parsed YAML against the exact frontmatter in the held entry.
/// Parsing is delegated to the host; no reduced YAML grammar is substituted.
pub fn Skill::verify_frontmatter(
  self : Skill,
  frontmatter : Json,
) -> Unit raise MCPError {
  guard frontmatter == Json::object(self.frontmatter) else {
    raise InvalidParams("Skill frontmatter mismatch")
  }
}

///|
#derive(Debug, Eq)
pub(all) struct ReadResourceDirectoryResult {
  resources : Array[ResourceDefinition]
  next_cursor : String?
  metadata : ResultMetadata
}

///|
pub fn ReadResourceDirectoryResult::from_json(
  value : Json,
) -> ReadResourceDirectoryResult raise MCPError {
  let fields = wire_object(value)
  guard fields.get("resources") is Some(Array(resources)) else {
    raise InvalidParams("Missing directory resources array")
  }
  {
    resources: resources.map(ResourceDefinition::from_json),
    next_cursor: wire_optional_string(fields, "nextCursor"),
    metadata: skill_result_metadata(value, ["resources", "nextCursor"]),
  }
}

///|
pub impl ToJson for ReadResourceDirectoryResult with fn to_json(self) {
  let fields = self.metadata.to_fields()
  fields.set(
    "resources",
    Json::array(self.resources.map(ResourceDefinition::to_json)),
  )
  fields.remove("nextCursor")
  wire_put_string(fields, "nextCursor", self.next_cursor)
  Json::object(fields)
}

///|
pub extend ReadResourceDirectoryResult with ToJson::{to_json}

///|
pub extend ReadResourceDirectoryResult with Eq::{equal, not_equal}

///|
pub extend ReadResourceDirectoryResult with Debug::{to_repr}
