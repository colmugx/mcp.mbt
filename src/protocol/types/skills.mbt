///|
#derive(Debug, Eq)
pub(all) struct SkillResource {
  uri : String
  digest : String
  size : JsonInteger
  extra_fields : MapJ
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
  frontmatter : MapJ
  resources : SkillManifest
  meta : MapJ?
  extra_fields : MapJ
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
pub fn SkillResource::from_json(v : Json) -> Self raise Err {
  let f = w_obj(v)
  let uri = w_str(f, "uri")
  let digest = w_str(f, "digest")
  let size = w_int(f, "size")
  req_p(
    digest =~ re"^sha256:[0-9a-f]{64}$" && size.is_nonnegative(),
    "Invalid skill resource digest or size",
  )
  { uri, digest, size, extra_fields: w_ext(f, ["uri", "digest", "size"]), }
}

///|
pub impl ToJson for SkillResource with fn to_json(s) {
  let f = w_ext(s.extra_fields, ["uri", "digest", "size"])
  p2(f, "uri", js(s.uri), "digest", js(s.digest))
  f.set("size", s.size.to_json())
  jo(f)
}

///|
pub fn Skill::from_json(v : Json) -> Self raise Err {
  let f = w_obj(v)
  let uri = w_str(f, "uri")
  let frontmatter = opt_p(w_oobj(f, "frontmatter"), "Missing skill frontmatter")
  let name = w_str(frontmatter, "name")
  let desc = w_str(frontmatter, "description")
  req_p(
    name.length() <= 64 &&
    name =~ re"^[a-z0-9]+(-[a-z0-9]+)*$" &&
    desc.length() > 0 &&
    desc.length() <= 1024 &&
    uri.has_suffix("/" + name + "/SKILL.md"),
    "Invalid skill name, description or URI",
  )
  let resources = match f.get("resources") {
    Some(String("dynamic")) => SkillManifest::Dynamic
    Some(Array(vs)) => {
      let entries = vs.map(SkillResource::from_json)
      let seen = Map([])
      let root = uri[:uri.length() - 8].to_owned()
      for e in entries {
        req_p(
          !seen.contains(e.uri) && e.uri.has_prefix(root),
          "Duplicate or out-of-scope skill resource",
        )
        let rel = e.uri[root.length():].to_owned()
        req_p(
          rel != "" &&
          !(rel =~ re"(^|.*/)[.]{1,2}(/.*|$)") &&
          !(rel =~ re"[\?#]") &&
          !rel.has_prefix("/") &&
          !rel.has_suffix("/") &&
          !rel.contains("//"),
          "Unsafe skill resource URI",
        )
        seen[e.uri] = ()
      }
      req_p(seen.contains(uri), "Skill manifest must include SKILL.md")
      SkillManifest::Static(entries)
    }
    _ => raise InvalidParams("Invalid skill manifest")
  }
  let meta = w_oobj(f, "_meta")
  let extra_fields = w_ext(f, ["uri", "frontmatter", "resources", "_meta"])
  { uri, frontmatter, resources, meta, extra_fields, }
}

///|
pub fn Skill::to_json(s : Self) -> Json {
  let f = w_ext(s.extra_fields, ["uri", "frontmatter", "resources", "_meta"])
  let rj : Json = if s.resources is Static(es) { Json(es) } else { "dynamic" }
  p2(f, "uri", js(s.uri), "frontmatter", jo(s.frontmatter.copy()))
  f.set("resources", rj)
  w_pmeta(f, s.meta)
  jo(f)
}

///|
fn skill_rmeta(v : Json, bf : ArrS) -> ResultMetadata raise Err {
  let m = ResultMetadata::from_json(v, body_fields=bf)
  req_p(
    m.result_type == Some("complete") &&
    m.ttl_ms is Some(_) &&
    m.cache_scope is Some(_),
    "Invalid skill result metadata",
  )
  m
}

///|
pub fn ListSkillsResult::from_json(v : Json) -> Self raise Err {
  let f = w_obj(v)
  let skills = w_arr(f, "skills", Skill::from_json)
  let next_cursor = w_ostr(f, "nextCursor")
  { skills, next_cursor, metadata: skill_rmeta(v, ["skills", "nextCursor"]), }
}

///|
pub fn GetSkillResult::from_json(v : Json) -> Self raise Err {
  let f = w_obj(v)
  let skill = Skill::from_json(opt_p(f.get("skill"), "Missing skill entry"))
  { skill, metadata: skill_rmeta(v, ["skill"]), }
}

///|
pub fn SkillResource::from_bytes(uri : String, bytes : Bytes) -> Self {
  {
    uri,
    digest: "sha256:" + @mooncry.bytes_to_hex(@mooncry.sha256(bytes)),
    size: JsonInteger::from_int(bytes.length()),
    extra_fields: {},
  }
}

///|
pub fn SkillResource::verify(s : Self, c : ResourceContents) -> Bytes raise Err {
  req_p(c.uri == s.uri, "Skill resource URI mismatch")
  let bytes = match c.data {
    Text(t) => {
      req_p(!c.extensions.contains("blob"), "Ambiguous skill resource content")
      @utf8.encode(t)
    }
    Blob(b) =>
      @base64.std_decode2bytes(b) catch {
        _ => raise InvalidParams("Invalid base64 skill resource")
      }
  }
  req_p(
    s.size == JsonInteger::from_int(bytes.length()),
    "Skill resource size mismatch: " + s.uri,
  )
  req_p(
    s.digest == "sha256:" + @mooncry.bytes_to_hex(@mooncry.sha256(bytes)),
    "Skill resource digest mismatch: " + s.uri,
  )
  bytes
}

///|
pub fn Skill::resource(s : Self, uri : String) -> SkillResource raise Err {
  guard s.resources is Static(es) else {
    raise InvalidParams("Dynamic skill has no verifiable manifest")
  }
  for e in es {
    let _ = if e.uri == uri { return e }
  }
  raise InvalidParams("Unlisted skill resource: " + uri)
}

///|
pub fn Skill::check_limits(s : Self) -> Unit raise Err {
  guard s.resources is Static(es) else {
    raise InvalidParams("Dynamic skill has no verifiable manifest")
  }
  req_p(es.length() <= 512, "Skill exceeds 512 files")
  let mut rem = 16777216
  for e in es {
    guard e.size.as_int() is Some(sz) && sz >= 0 && sz <= rem else {
      raise InvalidParams("Skill exceeds 16 MiB")
    }
    rem -= sz
  }
}

///|
pub fn Skill::verify_frontmatter(s : Self, fm : Json) -> Unit raise Err {
  req_p(fm == jo(s.frontmatter), "Skill frontmatter mismatch")
}

///|
#derive(Debug, Eq)
pub(all) struct ReadResourceDirectoryResult {
  resources : Array[ResourceDefinition]
  next_cursor : String?
  metadata : ResultMetadata
}

///|
pub fn ReadResourceDirectoryResult::from_json(v : Json) -> Self raise Err {
  let f = w_obj(v)
  let resources = w_arr(f, "resources", ResourceDefinition::from_json)
  {
    resources,
    next_cursor: w_ostr(f, "nextCursor"),
    metadata: skill_rmeta(v, ["resources", "nextCursor"]),
  }
}

///|
pub fn ReadResourceDirectoryResult::to_json(s : Self) -> Json {
  let f = s.metadata.to_fields()
  f.set("resources", Json(s.resources))
  f.remove("nextCursor")
  w_pstr(f, "nextCursor", s.next_cursor)
  jo(f)
}
