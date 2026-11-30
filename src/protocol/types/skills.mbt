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
  guard (digest =~ re"^sha256:[0-9a-f]{64}$") && size.is_nonnegative() else {
    raise InvalidParams("Invalid skill resource digest or size")
  }
  { uri, digest, size, extra_fields: wire_extensions(fields, ["uri", "digest", "size"]) }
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
  guard name.length() <= 64 && (name =~ re"^[a-z0-9]+(-[a-z0-9]+)*$") &&
    description.length() > 0 && description.length() <= 1024 &&
    uri.has_suffix("/" + name + "/SKILL.md") else {
    raise InvalidParams("Invalid skill name, description or URI")
  }
  let resources = match fields.get("resources") {
    Some(String("dynamic")) => SkillManifest::Dynamic
    Some(Array(values)) => {
      let entries = values.map(SkillResource::from_json)
      let seen : Map[String, Unit] = Map([])
      let root = uri[:uri.length() - 8].to_string()
      for entry in entries {
        if seen.contains(entry.uri) || !entry.uri.has_prefix(root) {
          raise InvalidParams("Duplicate or out-of-scope skill resource")
        }
        let relative = entry.uri[root.length():].to_string()
        guard relative != "" && !(relative =~ re"(^|.*/)[.]{1,2}(/.*|$)") &&
          !(relative =~ re"[\\?#]") && !relative.has_prefix("/") &&
          !relative.has_suffix("/") && !relative.contains("//") else {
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
    extra_fields: wire_extensions(fields, ["uri", "frontmatter", "resources", "_meta"]),
  }
}

///|
pub impl ToJson for Skill with fn to_json(self) {
  let fields = wire_extensions(self.extra_fields, ["uri", "frontmatter", "resources", "_meta"])
  fields.set("uri", Json::string(self.uri))
  fields.set("frontmatter", Json::object(self.frontmatter.copy()))
  fields.set("resources", match self.resources {
    Static(entries) => Json::array(entries.map(SkillResource::to_json))
    Dynamic => Json::string("dynamic")
  })
  wire_put_meta(fields, self.meta)
  Json::object(fields)
}

///|
fn skill_result_metadata(value : Json, body_fields : Array[String]) -> ResultMetadata raise MCPError {
  let metadata = ResultMetadata::from_json(value, body_fields~)
  guard metadata.result_type == Some("complete") &&
    metadata.ttl_ms is Some(_) && metadata.cache_scope is Some(_) else {
    raise InvalidParams("Skill result requires complete, ttlMs and cacheScope")
  }
  metadata
}

///|
pub fn ListSkillsResult::from_json(value : Json) -> ListSkillsResult raise MCPError {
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
