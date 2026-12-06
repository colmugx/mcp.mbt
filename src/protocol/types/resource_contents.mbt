///|
#derive(Eq, Debug)
pub(all) enum ResourceData {
  Text(String)
  Blob(String)
}

///|
#derive(Eq, Debug)
pub(all) struct ResourceContents {
  uri : String
  mime_type : String?
  data : ResourceData
  meta : MapJ?
  extensions : MapJ
}

///|
pub fn ResourceContents::text(
  text : String,
  uri~ : String,
  mime_type? : String,
) -> Self {
  { uri, mime_type, data: Text(text), meta: None, extensions: {}, }
}

///|
pub fn ResourceContents::blob(
  blob : String,
  uri~ : String,
  mime_type? : String,
) -> Self {
  { uri, mime_type, data: Blob(blob), meta: None, extensions: {}, }
}

///|
pub fn ResourceContents::from_json(v : Json) -> Self raise Err {
  let f = w_obj(v)
  let (data, owned) = if f.get("text") is Some(String(t)) {
    (ResourceData::Text(t), "text")
  } else {
    (ResourceData::Blob(w_str(f, "blob")), "blob")
  }
  let uri = w_str(f, "uri")
  {
    uri,
    mime_type: w_ostr(f, "mimeType"),
    data,
    meta: w_oobj(f, "_meta"),
    extensions: w_ext(f, ["uri", "mimeType", "_meta", owned]),
  }
}

///|
pub impl ToJson for ResourceContents with fn to_json(s) {
  let f = w_ext(s.extensions, ["uri", "mimeType", "_meta"])
  f.set("uri", js(s.uri))
  w_pstr(f, "mimeType", s.mime_type)
  w_pmeta(f, s.meta)
  let _ = if s.data is Text(t) {
    f["text"] = js(t)
  } else if s.data is Blob(b) {
    f["blob"] = js(b)
  }
  jo(f)
}

///|
#derive(Eq, Debug)
pub(all) struct ResourceLinkData {
  uri : String
  name : String
  title : String?
  description : String?
  mime_type : String?
  size : JsonInteger?
  icons : Array[Icon]?
}

///|
fn ResourceLinkData::from_fields(f : MapJ) -> Self raise Err {
  let uri = w_str(f, "uri")
  let name = w_str(f, "name")
  let title = w_ostr(f, "title")
  let description = w_ostr(f, "description")
  let mime_type = w_ostr(f, "mimeType")
  let (size, icons) = (w_oint(f, "size"), w_oarr(f, "icons", Icon::from_json))
  { uri, name, title, description, mime_type, size, icons, }
}

///|
fn ResourceLinkData::put_fields(s : Self, f : MapJ) -> Unit {
  p2(f, "uri", js(s.uri), "name", js(s.name))
  ps2(f, "title", s.title, "description", s.description)
  w_pstr(f, "mimeType", s.mime_type)
  w_pjson(f, "size", s.size.map(JsonInteger::to_json))
  w_put(f, "icons", s.icons)
}
