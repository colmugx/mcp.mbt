///|
#derive(Debug, Eq)
pub(all) struct ResourceDefinition {
  uri : String
  name : String
  title : String?
  description : String?
  mime_type : String?
  size : JsonInteger?
  icons : Array[Icon]?
  metadata : ContentMetadata
}

///|
pub fn ResourceDefinition::new(
  uri : String,
  name : String,
  title? : String,
  description? : String,
  mime_type? : String,
  size? : Int32,
  icons? : Array[Icon],
  metadata~ : ContentMetadata = ContentMetadata::empty(),
) -> Self {
  let size = size.map(JsonInteger::from_int)
  { uri, name, title, description, mime_type, size, icons, metadata, }
}

///|
let res_def_k : ArrS = [
  "uri", "name", "title", "description", "mimeType", "size", "icons",
]

///|
pub fn ResourceDefinition::from_json(v : Json) -> Self raise Err {
  let f = w_obj(v)
  let { uri, name, title, description, mime_type, size, icons, } = ResourceLinkData::from_fields(
    f,
  )
  let metadata = ContentMetadata::from_fields(f, res_def_k)
  { uri, name, title, description, mime_type, size, icons, metadata, }
}

///|
pub impl ToJson for ResourceDefinition with fn to_json(s) {
  let f = s.metadata.fields(res_def_k)
  let { uri, name, title, description, mime_type, size, icons, .. } = s
  let l : ResourceLinkData = {
    uri,
    name,
    title,
    description,
    mime_type,
    size,
    icons,
  }
  l.put_fields(f)
  jo(f)
}

///|
#derive(Debug, Eq)
pub(all) struct ResourceTemplateDefinition {
  uri_template : String
  name : String
  title : String?
  description : String?
  mime_type : String?
  icons : Array[Icon]?
  metadata : ContentMetadata
}

///|
pub fn ResourceTemplateDefinition::new(
  uri_template : String,
  name : String,
  title? : String,
  description? : String,
  mime_type? : String,
  icons? : Array[Icon],
  metadata~ : ContentMetadata = ContentMetadata::empty(),
) -> Self {
  { uri_template, name, title, description, mime_type, icons, metadata, }
}

///|
let tpl_k : ArrS = [
  "uriTemplate", "name", "title", "description", "mimeType", "icons",
]

///|
pub fn ResourceTemplateDefinition::from_json(v : Json) -> Self raise Err {
  let f = w_obj(v)
  let uri_template = w_str(f, "uriTemplate")
  let name = w_str(f, "name")
  let title = w_ostr(f, "title")
  let description = w_ostr(f, "description")
  let mime_type = w_ostr(f, "mimeType")
  let icons = w_oarr(f, "icons", Icon::from_json)
  let metadata = ContentMetadata::from_fields(f, tpl_k)
  { uri_template, name, title, description, mime_type, icons, metadata, }
}

///|
pub fn ResourceTemplateDefinition::to_json(s : Self) -> Json {
  let f = s.metadata.fields(tpl_k)
  p2(f, "uriTemplate", js(s.uri_template), "name", js(s.name))
  ps2(f, "title", s.title, "description", s.description)
  ignore((w_pstr(f, "mimeType", s.mime_type), w_put(f, "icons", s.icons)))
  jo(f)
}
