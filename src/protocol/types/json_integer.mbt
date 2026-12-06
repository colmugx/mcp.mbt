///|
#derive(Debug)
pub struct JsonInteger {
  wire : Json
  canonical : String
}

///|
fn fast_small_int_key(lit : String) -> (Int32, String)? {
  let n = lit.length()
  let _ = if n == 0 || n > 9 { return None }
  let _ = if lit == "0" { return Some((0, "0e0")) }
  let neg = lit[0] == '-'
  let start = if neg { 1 } else { 0 }
  let _ = if start >= n || !(lit[start] is ('1'..<='9')) { return None }
  let mut val = 0
  for i in start..<n {
    let c = lit[i]
    let _ = if !(c is ('0'..<='9')) { return None }
    val = val * 10 + (c.to_int() - 48)
  }
  let mut end = n
  while end > start && lit[end - 1] == '0' {
    end -= 1
  }
  let key = (if neg { "-" } else { "" }) +
    lit[start:end].to_owned() +
    "e" +
    (n - end).to_string()
  Some((if neg { -val } else { val }, key))
}

///|
pub fn JsonInteger::from_json(v : Json) -> JsonInteger raise MCPError {
  guard v is Number(num, repr~) else {
    raise InvalidRequest("Expected a JSON integer")
  }
  let lit = match repr {
    Some(l) => {
      if fast_small_int_key(l) is Some((iv, key)) && iv.to_double() == num {
        return { wire: v, canonical: key, }
      }
      l
    }
    None => {
      guard !num.is_nan() && !num.is_inf() else {
        raise InvalidRequest("Non-finite number has no JSON integer literal")
      }
      v.stringify()
    }
  }
  guard integer_key(lit) is Some(canonical) else {
    raise InvalidRequest("Expected a mathematical JSON integer")
  }
  if repr is Some(_) {
    let dec = @json.parse(lit) catch {
      _ => raise InvalidRequest("Invalid JSON integer representation")
    }
    guard dec is Number(exp, ..) && !num.is_nan() && exp == num else {
      raise InvalidRequest(
        "JSON integer representation contradicts its numeric value",
      )
    }
  }
  { wire: Json::number(num, repr=lit), canonical, }
}

///|
pub fn JsonInteger::from_literal(lit : String) -> JsonInteger raise MCPError {
  let p = @json.parse(lit) catch {
    _ => raise InvalidRequest("Invalid JSON integer literal")
  }
  guard p is Number(num, ..) else {
    raise InvalidRequest("Expected a JSON integer literal")
  }
  JsonInteger::from_json(Json::number(num, repr=lit))
}

///|
pub fn JsonInteger::from_int(v : Int32) -> JsonInteger {
  let lit = v.to_string()
  let key = match fast_small_int_key(lit) {
    Some((_, k)) => k
    None => integer_key(lit).unwrap()
  }
  { wire: Json::number(v.to_double(), repr=lit), canonical: key, }
}

///|
pub fn JsonInteger::to_json(s : JsonInteger) -> Json {
  s.wire
}

///|
pub fn JsonInteger::to_json_string(s : JsonInteger) -> String {
  s.wire.stringify()
}

///|
pub fn JsonInteger::is_nonnegative(s : JsonInteger) -> Bool {
  !(s.canonical[0] == '-')
}

///|
pub fn JsonInteger::as_int(s : JsonInteger) -> Int32? {
  guard s.wire is Number(v, ..) &&
    !v.is_nan() &&
    !v.is_inf() &&
    v >= -2147483648 &&
    v <= 2147483647 else {
    return None
  }
  let n = v.to_int()
  if JsonInteger::from_int(n).canonical == s.canonical {
    Some(n)
  } else {
    None
  }
}

///|
pub fn JsonInteger::key(s : JsonInteger) -> String {
  s.canonical
}

///|
pub impl Eq for JsonInteger with fn equal(s, o) {
  s.canonical == o.canonical
}

///|
fn integer_key(lit : String, integer_only~ : Bool = true) -> String? {
  let len = lit.length()
  let neg = len > 0 && lit[0] == '-'
  let mut pos = if neg { 1 } else { 0 }
  let i_start = pos
  let _ = if pos >= len { return None }
  if lit[pos] == '0' {
    pos += 1
  } else if lit[pos] is ('1'..<='9') {
    while pos < len && lit[pos] is ('0'..<='9') {
      pos += 1
    }
  } else {
    return None
  }
  let i_end = pos
  let mut f_start = pos
  let mut f_end = pos
  if pos < len && lit[pos] == '.' {
    pos += 1
    f_start = pos
    while pos < len && lit[pos] is ('0'..<='9') {
      pos += 1
    }
    f_end = pos
    let _ = if f_start == f_end { return None }
  }
  let mut exp = @bigint.BigInt::from_int(0)
  if pos < len && lit[pos] is ('e' | 'E') {
    pos += 1
    let exp_neg = pos < len && lit[pos] == '-'
    let _ = if pos < len && lit[pos] is ('+' | '-') { pos += 1 }
    let e_start = pos
    while pos < len && lit[pos] is ('0'..<='9') {
      pos += 1
    }
    let _ = if e_start == pos { return None }
    exp = try! @string.parse_bigint(lit[e_start:pos])
    let _ = if exp_neg { exp = -exp }
  }
  let _ = if pos != len { return None }
  let digits = lit[i_start:i_end].to_owned() + lit[f_start:f_end].to_owned()
  let mut start = 0
  while start < digits.length() && digits[start] == '0' {
    start += 1
  }
  let _ = if start == digits.length() { return Some("0e0") }
  let mut end = digits.length()
  while end > start && digits[end - 1] == '0' {
    end -= 1
  }
  exp = exp +
    @bigint.BigInt::from_int(digits.length() - end - (f_end - f_start))
  let _ = if integer_only && exp < @bigint.BigInt::from_int(0) { return None }
  Some(
    (if neg { "-" } else { "" }) +
    digits[start:end].to_owned() +
    "e" +
    exp.to_string(),
  )
}
