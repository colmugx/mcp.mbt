///|
#derive(Debug, Eq)
pub(all) enum CacheScope {
  Public
  Private
}

///|
#derive(Debug, Eq)
pub(all) struct ResultMetadata {
  result_type : String?
  ttl_ms : JsonInteger?
  cache_scope : CacheScope?
  meta : MapJ?
  extensions : MapJ
}

///|
pub fn ResultMetadata::empty() -> Self {
  let (result_type, ttl_ms, cache_scope, meta) = (None, None, None, None)
  { result_type, ttl_ms, cache_scope, meta, extensions: {}, }
}

///|
pub fn ResultMetadata::from_json(
  v : Json,
  body_fields~ : ArrS,
) -> Self raise Err {
  let f = w_obj(v)
  let ttl_ms = w_oint(f, "ttlMs")
  let _ = if ttl_ms is Some(t) {
    req_p(
      t.is_nonnegative(),
      "Invalid ttlMs: expected a nonnegative finite integer",
    )
  }
  let cache_scope = match f.get("cacheScope") {
    None => None
    Some(String("public")) => Some(Public)
    Some(String("private")) => Some(Private)
    _ => raise InvalidParams("Invalid cacheScope")
  }
  let (result_type, meta) = (w_ostr(f, "resultType"), w_oobj(f, "_meta"))
  let extensions = w_ext(
    f,
    body_fields + ["resultType", "ttlMs", "cacheScope", "_meta"],
  )
  { result_type, ttl_ms, cache_scope, meta, extensions, }
}

///|
pub fn ResultMetadata::server_info(s : Self) -> Json? {
  if s.meta is Some(m) {
    m.get("io.modelcontextprotocol/serverInfo")
  } else {
    None
  }
}

///|
fn ResultMetadata::to_fields(s : Self) -> MapJ {
  let f = w_ext(s.extensions, ["resultType", "ttlMs", "cacheScope", "_meta"])
  let cs = s.cache_scope.map(c => if c is Public { "public" } else { "private" })
  ps2(f, "resultType", s.result_type, "cacheScope", cs)
  w_pjson(f, "ttlMs", s.ttl_ms.map(JsonInteger::to_json))
  w_pmeta(f, s.meta)
  f
}

///|
pub fn ResultMetadata::to_json(s : Self) -> Json {
  jo(s.to_fields())
}
