///|
#derive(Debug, Eq)
pub(all) struct ResourceReadResult {
  contents : Array[ResourceContents]
  metadata : ResultMetadata
}

///|
pub fn ResourceReadResult::new(
  contents : Array[ResourceContents],
  metadata~ : ResultMetadata = ResultMetadata::empty(),
) -> Self {
  { contents, metadata, }
}

///|
pub fn ResourceReadResult::text(
  text : String,
  uri~ : String,
  mime_type? : String,
) -> Self {
  ResourceReadResult::new([ResourceContents::text(text, uri~, mime_type?)])
}

///|
pub fn ResourceReadResult::blob(
  blob : String,
  uri~ : String,
  mime_type? : String,
) -> Self {
  ResourceReadResult::new([ResourceContents::blob(blob, uri~, mime_type?)])
}

///|
pub fn ResourceReadResult::from_json(v : Json) -> Self raise Err {
  {
    contents: w_arr(w_obj(v), "contents", ResourceContents::from_json),
    metadata: ResultMetadata::from_json(v, body_fields=["contents"]),
  }
}

///|
pub fn ResourceReadResult::to_json(s : Self) -> Json {
  let f = w_ext(s.metadata.to_fields(), ["contents"])
  f["contents"] = Json(s.contents)
  jo(f)
}
