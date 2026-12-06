///|
#derive(Debug, Eq)
pub(all) struct ToolResult {
  content : Array[ContentBlock]
  structured_content : Json?
  is_error : Bool?
  metadata : ResultMetadata
}

///|
pub fn ToolResult::success(content : Array[ContentBlock]) -> Self {
  let (structured_content, is_error) = (None, Some(false))
  { content, structured_content, is_error, metadata: ResultMetadata::empty(), }
}

///|
pub fn ToolResult::text(text : String) -> Self {
  ToolResult::success([ContentBlock::text(text)])
}

///|
pub fn ToolResult::error(message : String) -> Self {
  { ..ToolResult::text(message), is_error: Some(true), }
}

///|
/// ```mbt check
/// test {
///   let r = @types.ToolResult::structured(Json::null())
///   assert_eq(r.structured_content, Some(Json::null()))
///   assert_eq(r.to_json(), {
///     "content": [],
///     "structuredContent": null,
///     "isError": false,
///   })
/// }
/// ```
pub fn ToolResult::structured(
  v : Json,
  content~ : Array[ContentBlock] = [],
) -> Self {
  { ..ToolResult::success(content), structured_content: Some(v), }
}

///|
pub fn ToolResult::from_json(v : Json) -> Self raise MCPError {
  let k = ["content", "structuredContent", "isError"]
  let (f, metadata) = (w_obj(v), ResultMetadata::from_json(v, body_fields=k))
  {
    content: w_arr(f, "content", ContentBlock::from_json),
    structured_content: f.get("structuredContent"),
    is_error: w_obool(f, "isError"),
    metadata,
  }
}

///|
pub fn ToolResult::to_json(s : Self) -> Json {
  let f = w_ext(s.metadata.to_fields(), [
    "content", "structuredContent", "isError",
  ])
  ignore((f.set("content", Json(s.content)), w_pbool(f, "isError", s.is_error)))
  w_pjson(f, "structuredContent", s.structured_content)
  Json::object(f)
}
