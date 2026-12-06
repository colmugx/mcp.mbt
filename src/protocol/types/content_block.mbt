///|
#derive(Eq, Debug)
pub(all) enum ContentBlock {
  Text(String, metadata~ : ContentMetadata)
  Image(String, mime_type~ : String, metadata~ : ContentMetadata)
  Audio(String, mime_type~ : String, metadata~ : ContentMetadata)
  ResourceLink(ResourceLinkData, metadata~ : ContentMetadata)
  EmbeddedResource(ResourceContents, metadata~ : ContentMetadata)
  Unknown(Json)
}

///|
pub fn ContentBlock::text(
  text : String,
  metadata~ : ContentMetadata = ContentMetadata::empty(),
) -> Self {
  Text(text, metadata~)
}

///|
pub fn ContentBlock::image(
  data : String,
  mime_type~ : String,
  metadata~ : ContentMetadata = ContentMetadata::empty(),
) -> Self {
  Image(data, mime_type~, metadata~)
}

///|
pub fn ContentBlock::audio(
  data : String,
  mime_type~ : String,
  metadata~ : ContentMetadata = ContentMetadata::empty(),
) -> Self {
  Audio(data, mime_type~, metadata~)
}

///|
pub fn ContentBlock::resource_link(
  uri : String,
  name~ : String,
  title? : String,
  description? : String,
  mime_type? : String,
  size? : Int32,
  icons? : Array[Icon],
  metadata~ : ContentMetadata = ContentMetadata::empty(),
) -> Self {
  let size = size.map(JsonInteger::from_int)
  ResourceLink(
    { uri, name, title, description, mime_type, size, icons, },
    metadata~,
  )
}

///|
pub fn ContentBlock::resource(
  resource : ResourceContents,
  metadata~ : ContentMetadata = ContentMetadata::empty(),
) -> Self {
  EmbeddedResource(resource, metadata~)
}

///|
let rlink_k : ArrS = [
  "type", "uri", "name", "title", "description", "mimeType", "size", "icons",
]

///|
pub fn ContentBlock::from_json(v : Json) -> Self raise Err {
  let f = w_obj(v)
  let mf = ks => ContentMetadata::from_fields(f, ks)
  match w_str(f, "type") {
    "text" => Text(w_str(f, "text"), metadata=mf(["type", "text"]))
    "image" =>
      Image(
        w_str(f, "data"),
        mime_type=w_str(f, "mimeType"),
        metadata=mf(["type", "data", "mimeType"]),
      )
    "audio" =>
      Audio(
        w_str(f, "data"),
        mime_type=w_str(f, "mimeType"),
        metadata=mf(["type", "data", "mimeType"]),
      )
    "resource_link" =>
      ResourceLink(ResourceLinkData::from_fields(f), metadata=mf(rlink_k))
    "resource" =>
      EmbeddedResource(
        ResourceContents::from_json(
          opt_p(f.get("resource"), "Missing embedded resource"),
        ),
        metadata=mf(["type", "resource"]),
      )
    _ => Unknown(jo(f.copy()))
  }
}

///|
pub impl ToJson for ContentBlock with fn to_json(s) {
  let mk = (m : ContentMetadata, ks : ArrS, t : String) => {
    let f = m.fields(ks)
    f["type"] = js(t)
    f
  }
  match s {
    Text(t, metadata~) => {
      let f = mk(metadata, ["type", "text"], "text")
      f["text"] = js(t)
      jo(f)
    }
    Image(d, mime_type~, metadata~) => {
      let f = mk(metadata, ["type", "data", "mimeType"], "image")
      p2(f, "data", js(d), "mimeType", js(mime_type))
      jo(f)
    }
    Audio(d, mime_type~, metadata~) => {
      let f = mk(metadata, ["type", "data", "mimeType"], "audio")
      p2(f, "data", js(d), "mimeType", js(mime_type))
      jo(f)
    }
    ResourceLink(l, metadata~) => {
      let f = mk(metadata, rlink_k, "resource_link")
      l.put_fields(f)
      jo(f)
    }
    EmbeddedResource(r, metadata~) => {
      let f = mk(metadata, ["type", "resource"], "resource")
      f["resource"] = Json(r)
      jo(f)
    }
    Unknown(Object(f)) => jo(f.copy())
    Unknown(v) => v
  }
}
