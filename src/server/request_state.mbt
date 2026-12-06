///|
let request_state_aad : Bytes = @utf8.encode("mcp-requeststate-v1")

///|
let request_state_clock_skew : Int32 = 5

///|
pub(all) struct RequestStatePayload {
  principal : String?
  expires_at : Int32
  request_method : String
  params_digest : String
  state : Json
}

///|
pub(all) struct RequestStateContext {
  principal : String?
  request_method : String
  params : Json
}

///|
pub trait RequestStateCodec {
  fn seal(Self, RequestStatePayload, now~ : Int32) -> String
  fn open(Self, String, RequestStateContext, now~ : Int32) -> RequestStatePayload?
}

///|
pub struct AesGcmStateCodec {
  key : Bytes
}

///|
pub fn AesGcmStateCodec::with_key(key : Bytes) -> AesGcmStateCodec {
  if key.length() != 32 {
    abort("AesGcmStateCodec: key must be 32 bytes (AES-256)")
  }
  { key, }
}

///|
pub fn AesGcmStateCodec::AesGcmStateCodec() -> AesGcmStateCodec {
  match @env.rand(32) {
    Some(k) => AesGcmStateCodec::with_key(k)
    None =>
      abort(
        "AesGcmStateCodec: secure platform entropy unavailable for requestState key",
      )
  }
}

///|
impl RequestStateCodec for AesGcmStateCodec with fn seal(
  s,
  p : RequestStatePayload,
  now~ : Int32,
) -> String {
  ignore(now)
  let pt = @utf8.encode(
    Json::object({
      "principal": match p.principal {
        Some(pr) => Json::string(pr)
        None => Json::null()
      },
      "expires_at": p.expires_at,
      "request_method": p.request_method,
      "params_digest": p.params_digest,
      "state": p.state,
    }).stringify(),
  )
  let nonce = @env.rand(12).unwrap()
  let { ct, tag, } = @mooncry.aes_gcm_encrypt(
    pt,
    s.key,
    nonce,
    request_state_aad,
  )
  base64url_encode(nonce + ct + tag)
}

///|
impl RequestStateCodec for AesGcmStateCodec with fn open(
  s,
  blob : String,
  ctx : RequestStateContext,
  now~ : Int32,
) -> RequestStatePayload? {
  let raw = base64url_decode(blob)
  let _ = if raw.length() < 28 { return None }
  let (ct_len, nonce) = (raw.length() - 28, raw[0:12].to_owned())
  let ct = raw[12:12 + ct_len].to_owned()
  let tag = raw[12 + ct_len:28 + ct_len].to_owned()
  guard @mooncry.aes_gcm_decrypt(ct, s.key, nonce, request_state_aad, tag)
    is Ok(pt) else {
    return None
  }
  guard parse_payload_json(@utf8.decode_lossy(pt)) is Some(p) &&
    p.principal == ctx.principal &&
    p.request_method == ctx.request_method &&
    p.params_digest == params_digest(ctx.params) &&
    now.to_int64() <=
    p.expires_at.to_int64() + request_state_clock_skew.to_int64() else {
    return None
  }
  Some(p)
}

///|
pub extend AesGcmStateCodec with RequestStateCodec::{seal, open}

///|
fn base64url_encode(data : Bytes) -> String {
  @base64.url_encode2str(
    FixedArray::makei(data.length(), i => data[i]),
    no_padding=true,
  )
}

///|
fn base64url_decode(encoded : String) -> Bytes {
  @base64.url_decode2bytes(encoded, no_padding=true) catch {
    _ => b""
  }
}

///|
fn params_digest(params : Json) -> String {
  @mooncry.bytes_to_hex(@mooncry.sha256(@utf8.encode(canonical_json(params))))
}

///|
fn canonical_json(v : Json) -> String {
  match v {
    Object(o) => {
      let ps = o.to_array()
      ps.sort_by((a, b) => a.0.compare(b.0))
      "{" +
      ps
      .map(p => Json::string(p.0).stringify() + ":" + canonical_json(p.1))
      .join(",") +
      "}"
    }
    Array(a) => "[" + a.map(canonical_json).join(",") + "]"
    _ => v.stringify()
  }
}

///|
fn parse_payload_json(s : String) -> RequestStatePayload? {
  let j = @validation.parse_json(s) catch { _ => return None }
  guard j is Object(o) &&
    get_number_field(j, "expires_at") is Some(exp) &&
    o.get("request_method") is Some(String(rm)) &&
    o.get("params_digest") is Some(String(pd)) &&
    o.get("state") is Some(st) else {
    return None
  }
  let principal = match o.get("principal") {
    Some(String(p)) => Some(p)
    _ => None
  }
  Some({
    principal,
    expires_at: exp,
    request_method: rm,
    params_digest: pd,
    state: st,
  })
}

///|
fn get_number_field(j : Json, k : String) -> Int32? {
  guard j is Object(o) && o.get(k) is Some(v) else { return None }
  try JsonInteger::from_json(v) catch {
    _ => None
  } noraise {
    i => i.as_int()
  }
}
