///|
#derive(Debug, Eq)
pub(all) struct DiscoverResult {
  supported_versions : ArrS
  capabilities : ServerCapabilities
  instructions : String?
  metadata : ResultMetadata
}

///|
pub fn DiscoverResult::new(
  supported_versions : ArrS,
  capabilities : ServerCapabilities,
  instructions? : String,
  metadata~ : ResultMetadata = ResultMetadata::empty(),
) -> Self {
  { supported_versions, capabilities, instructions, metadata, }
}

///|
pub fn DiscoverResult::from_json(v : Json) -> Self raise Err {
  let f = w_obj(v)
  let supported_versions = opt_p(
    w_ostrs(f, "supportedVersions"),
    "Missing supportedVersions",
  )
  let capabilities = ServerCapabilities::from_json(
    opt_p(f.get("capabilities"), "Missing capabilities"),
  )
  let instructions = w_ostr(f, "instructions")
  let metadata = ResultMetadata::from_json(v, body_fields=[
    "supportedVersions", "capabilities", "instructions",
  ])
  { supported_versions, capabilities, instructions, metadata, }
}

///|
pub fn DiscoverResult::to_json(s : Self) -> Json {
  let f = s.metadata.to_fields()
  p2(
    f,
    "supportedVersions",
    Json(s.supported_versions),
    "capabilities",
    s.capabilities.to_json(),
  )
  f.remove("instructions")
  w_pstr(f, "instructions", s.instructions)
  jo(f)
}
