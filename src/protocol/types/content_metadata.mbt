///|
#derive(Eq, Debug)
pub(all) enum Role {
  User
  Assistant
}

///|
pub impl ToJson for Role with fn to_json(s) {
  js(if s is User { "user" } else { "assistant" })
}

///|
fn Role::from_json(v : Json) -> Self raise Err {
  match v {
    String("user") => User
    String("assistant") => Assistant
    _ => raise InvalidParams("Invalid annotation audience role")
  }
}

///|
#derive(Eq, Debug)
pub(all) struct Annotations {
  audience : Array[Role]?
  priority : JsonNumber?
  last_modified : String?
  extensions : MapJ
}

///|
pub fn Annotations::from_json(v : Json) -> Self raise Err {
  let f = w_obj(v)
  let priority = w_onum(f, "priority")
  let _ = if priority is Some(p) {
    req_p(
      exact_unit_range(p.key()),
      "Annotation priority must be between 0 and 1",
    )
  }
  let audience = w_oarr(f, "audience", Role::from_json)
  {
    audience,
    priority,
    last_modified: w_ostr(f, "lastModified"),
    extensions: w_ext(f, ["audience", "priority", "lastModified"]),
  }
}

///|
pub impl ToJson for Annotations with fn to_json(s) {
  let f = w_ext(s.extensions, ["audience", "priority", "lastModified"])
  w_put(f, "audience", s.audience)
  w_pjson(f, "priority", s.priority.map(JsonNumber::to_json))
  w_pstr(f, "lastModified", s.last_modified)
  jo(f)
}

///|
#derive(Eq, Debug)
pub(all) enum IconTheme {
  Light
  Dark
}

///|
#derive(Eq, Debug)
pub(all) struct Icon {
  src : String
  mime_type : String?
  sizes : ArrS?
  theme : IconTheme?
  extensions : MapJ
}

///|
pub fn Icon::from_json(v : Json) -> Self raise Err {
  let f = w_obj(v)
  let theme = match f.get("theme") {
    None => None
    Some(String("light")) => Some(Light)
    Some(String("dark")) => Some(Dark)
    _ => raise InvalidParams("Invalid icon theme")
  }
  let src = w_str(f, "src")
  let mime_type = w_ostr(f, "mimeType")
  let sizes = w_ostrs(f, "sizes")
  {
    src,
    mime_type,
    sizes,
    theme,
    extensions: w_ext(f, ["src", "mimeType", "sizes", "theme"]),
  }
}

///|
pub impl ToJson for Icon with fn to_json(s) {
  let f = w_ext(s.extensions, ["src", "mimeType", "sizes", "theme"])
  f.set("src", js(s.src))
  w_pstr(f, "mimeType", s.mime_type)
  w_put(f, "sizes", s.sizes)
  w_pstr(
    f,
    "theme",
    s.theme.map(t => if t is Light { "light" } else { "dark" }),
  )
  jo(f)
}

///|
#derive(Eq, Debug)
pub(all) struct ContentMetadata {
  annotations : Annotations?
  meta : MapJ?
  extensions : MapJ
}

///|
pub fn ContentMetadata::empty() -> Self {
  { annotations: None, meta: None, extensions: {}, }
}

///|
fn ContentMetadata::from_fields(f : MapJ, owned : ArrS) -> Self raise Err {
  let annotations = f.get("annotations").map(Annotations::from_json)
  let meta = w_oobj(f, "_meta")
  { annotations, meta, extensions: w_ext(f, owned + ["annotations", "_meta"]), }
}

///|
fn ContentMetadata::fields(s : Self, owned : ArrS) -> MapJ {
  let f = w_ext(s.extensions, owned + ["annotations", "_meta"])
  ignore((w_put(f, "annotations", s.annotations), w_pmeta(f, s.meta)))
  f
}
