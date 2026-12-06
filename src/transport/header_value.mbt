///|
pub fn encode_base64(bytes : Bytes) -> String {
  @base64.std_encode2str(FixedArray::makei(bytes.length(), i => bytes[i]))
}

///|
pub fn decode_base64(s : String) -> Bytes? {
  Some(@base64.std_decode2bytes(s)) catch {
    _ => None
  }
}

///|
pub fn encode_base64_sentinel(value : String) -> String {
  "=?base64?" + encode_base64(@utf8.encode(value)) + "?="
}

///|
pub fn decode_base64_sentinel(v : String) -> String? {
  guard looks_like_sentinel(v) && v.length() >= 11 else { return None }
  match decode_base64(v[9:v.length() - 2].to_owned()) {
    Some(bs) => Some(@utf8.decode(bs[:])) catch { _ => None }
    None => None
  }
}

///|
pub fn looks_like_sentinel(v : String) -> Bool {
  v.has_prefix("=?base64?") && v.has_suffix("?=")
}

///|
pub fn is_header_safe(v : String) -> Bool {
  let _ = if v.is_empty() { return true }
  let _ = if v.get_char(0) is Some(' ' | '\t') ||
    v.get_char(v.length() - 1) is Some(' ' | '\t') {
    return false
  }
  is_valid_header_characters(v) && !looks_like_sentinel(v)
}

///|
pub fn encode_header_value(v : String) -> String {
  if is_header_safe(v) {
    v
  } else {
    encode_base64_sentinel(v)
  }
}

///|
pub fn is_valid_header_characters(v : String) -> Bool {
  v
  .iter()
  .all(c => {
    let cp = c.to_int()
    cp == 0x20 || cp == 0x09 || (cp >= 0x21 && cp <= 0x7E)
  })
}
