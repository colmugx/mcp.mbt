///|
#derive(Debug, Eq)
pub(all) struct ToolUseContent {
  id : String
  name : String
  input : MapJ
  meta : MapJ?
  extensions : MapJ
}

///|
#derive(Debug, Eq)
pub(all) struct ToolResultContent {
  tool_use_id : String
  content : Array[ContentBlock]
  structured_content : Json?
  is_error : Bool?
  meta : MapJ?
  extensions : MapJ
}

///|
#derive(Debug, Eq)
pub(all) enum SamplingContentBlock {
  Content(ContentBlock)
  ToolUse(ToolUseContent)
  ToolResult(ToolResultContent)
  Unknown(Json)
}

///|
#derive(Debug, Eq)
pub(all) enum SamplingContent {
  Single(SamplingContentBlock)
  Multiple(Array[SamplingContentBlock])
}

///|
pub fn ToolUseContent::new(
  id : String,
  name : String,
  input : MapJ,
  meta? : MapJ,
) -> Self {
  { id, name, input, meta, extensions: {}, }
}

///|
pub fn ToolUseContent::from_json(v : Json) -> Self raise Err {
  let f = w_obj(v)
  req_p(w_str(f, "type") == "tool_use", "Expected tool_use content")
  let (id, name, meta) = (w_str(f, "id"), w_str(f, "name"), w_oobj(f, "_meta"))
  let input = opt_p(w_oobj(f, "input"), "Tool use input must be an object")
  let extensions = w_ext(f, ["type", "id", "name", "input", "_meta"])
  { id, name, input, meta, extensions, }
}

///|
pub impl ToJson for ToolUseContent with fn to_json(s) {
  let f = w_ext(s.extensions, ["type", "id", "name", "input", "_meta"])
  p2(f, "type", "tool_use", "id", js(s.id))
  p2(f, "name", js(s.name), "input", jo(s.input.copy()))
  w_pmeta(f, s.meta)
  jo(f)
}

///|
pub fn ToolResultContent::new(
  tool_use_id : String,
  content : Array[ContentBlock],
  structured_content? : Json,
  is_error? : Bool,
  meta? : MapJ,
) -> Self {
  { tool_use_id, content, structured_content, is_error, meta, extensions: {}, }
}

///|
let tr_k : ArrS = [
  "type", "toolUseId", "content", "structuredContent", "isError", "_meta",
]

///|
pub fn ToolResultContent::from_json(v : Json) -> Self raise Err {
  let f = w_obj(v)
  req_p(w_str(f, "type") == "tool_result", "Expected tool_result content")
  let (tool_use_id, is_error) = (w_str(f, "toolUseId"), w_obool(f, "isError"))
  let content = w_arr(f, "content", ContentBlock::from_json)
  let meta = w_oobj(f, "_meta")
  let structured_content = f.get("structuredContent")
  let extensions = w_ext(f, tr_k)
  { tool_use_id, content, structured_content, is_error, meta, extensions, }
}

///|
pub impl ToJson for ToolResultContent with fn to_json(s) {
  let f = w_ext(s.extensions, tr_k)
  p2(f, "type", "tool_result", "toolUseId", js(s.tool_use_id))
  f.set("content", Json(s.content))
  w_pjson(f, "structuredContent", s.structured_content)
  w_pbool(f, "isError", s.is_error)
  w_pmeta(f, s.meta)
  jo(f)
}

///|
pub fn SamplingContentBlock::from_json(v : Json) -> Self raise Err {
  match w_str(w_obj(v), "type") {
    "text" | "image" | "audio" => Content(ContentBlock::from_json(v))
    "tool_use" => ToolUse(ToolUseContent::from_json(v))
    "tool_result" => ToolResult(ToolResultContent::from_json(v))
    "resource" | "resource_link" =>
      raise InvalidParams(
        "Resource content is only allowed inside a sampling tool_result",
      )
    _ => Unknown(v)
  }
}

///|
pub impl ToJson for SamplingContentBlock with fn to_json(s) {
  match s {
    Content(v) => Json(v)
    ToolUse(v) => Json(v)
    ToolResult(v) => Json(v)
    Unknown(v) => v
  }
}

///|
pub fn SamplingContent::text(v : String) -> Self {
  Single(Content(ContentBlock::text(v)))
}

///|
pub fn SamplingContent::from_json(v : Json) -> Self raise Err {
  if v is Array(vs) {
    Multiple(vs.map(SamplingContentBlock::from_json))
  } else {
    Single(SamplingContentBlock::from_json(v))
  }
}

///|
pub impl ToJson for SamplingContent with fn to_json(s) {
  if s is Single(v) {
    Json(v)
  } else if s is Multiple(vs) {
    Json(vs)
  } else {
    null
  }
}
