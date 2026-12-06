///|
pub fn PromptArgument::new(
  name : String,
  title? : String,
  description? : String,
  required? : Bool,
) -> Self {
  { name, title, description, required, extensions: {}, }
}

///|
pub fn PromptArgument::from_json(v : Json) -> Self raise Err {
  let f = w_obj(v)
  let name = w_str(f, "name")
  let title = w_ostr(f, "title")
  let description = w_ostr(f, "description")
  let required = w_obool(f, "required")
  let extensions = w_ext(f, ["name", "title", "description", "required"])
  { name, title, description, required, extensions, }
}

///|
pub impl ToJson for PromptArgument with fn to_json(s) {
  let f = w_ext(s.extensions, ["name", "title", "description", "required"])
  f.set("name", js(s.name))
  ps2(f, "title", s.title, "description", s.description)
  w_pbool(f, "required", s.required)
  jo(f)
}

///|
#derive(Debug, Eq)
pub(all) struct PromptDefinition {
  name : String
  title : String?
  description : String?
  arguments : Array[PromptArgument]?
  icons : Array[Icon]?
  meta : MapJ?
  extensions : MapJ
}

///|
pub fn PromptDefinition::new(
  name : String,
  title? : String,
  description? : String,
  arguments? : Array[PromptArgument],
  icons? : Array[Icon],
  meta? : MapJ,
) -> Self {
  { name, title, description, arguments, icons, meta, extensions: {}, }
}

///|
let pdef_k : ArrS = [
  "name", "title", "description", "arguments", "icons", "_meta",
]

///|
pub fn PromptDefinition::from_json(v : Json) -> Self raise Err {
  let f = w_obj(v)
  let name = w_str(f, "name")
  let title = w_ostr(f, "title")
  let description = w_ostr(f, "description")
  let arguments = w_oarr(f, "arguments", PromptArgument::from_json)
  let icons = w_oarr(f, "icons", Icon::from_json)
  let (meta, extensions) = (w_oobj(f, "_meta"), w_ext(f, pdef_k))
  { name, title, description, arguments, icons, meta, extensions, }
}

///|
pub fn PromptDefinition::to_json(s : Self) -> Json {
  let f = w_ext(s.extensions, pdef_k)
  f.set("name", js(s.name))
  ps2(f, "title", s.title, "description", s.description)
  w_put(f, "arguments", s.arguments)
  w_put(f, "icons", s.icons)
  w_pmeta(f, s.meta)
  jo(f)
}

///|
pub fn PromptMessage::new(role : Role, content : ContentBlock) -> Self {
  {
    role: if role is User {
      "user"
    } else {
      "assistant"
    },
    content,
    extensions: {},
  }
}

///|
pub fn PromptMessage::from_json(v : Json) -> Self raise Err {
  let f = w_obj(v)
  let role = w_str(f, "role")
  req_p(role == "user" || role == "assistant", "Invalid prompt message role")
  let content = ContentBlock::from_json(
    opt_p(f.get("content"), "Missing prompt message content"),
  )
  { role, content, extensions: w_ext(f, ["role", "content"]), }
}

///|
pub impl ToJson for PromptMessage with fn to_json(s) {
  let f = w_ext(s.extensions, ["role", "content"])
  p2(f, "role", js(s.role), "content", Json(s.content))
  jo(f)
}

///|
pub fn GetPromptResult::new(
  messages : Array[PromptMessage],
  description? : String,
  metadata~ : ResultMetadata = ResultMetadata::empty(),
) -> Self {
  { messages, description, metadata, }
}

///|
pub fn GetPromptResult::from_json(v : Json) -> Self raise Err {
  let f = w_obj(v)
  let messages = w_arr(f, "messages", PromptMessage::from_json)
  let description = w_ostr(f, "description")
  {
    messages,
    description,
    metadata: ResultMetadata::from_json(v, body_fields=[
      "description", "messages",
    ]),
  }
}

///|
pub fn GetPromptResult::to_json(s : Self) -> Json {
  let f = w_ext(s.metadata.to_fields(), ["description", "messages"])
  f.set("messages", Json(s.messages))
  w_pstr(f, "description", s.description)
  jo(f)
}
