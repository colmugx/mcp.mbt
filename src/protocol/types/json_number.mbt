///|
#derive(Debug)
pub struct JsonNumber {
  wire : Json
  canonical : String
}

///|
pub fn JsonNumber::from_json(v : Json) -> JsonNumber raise MCPError {
  guard v is Number(num, repr~) else {
    raise InvalidParams("Expected a JSON number")
  }
  let lit = match repr {
    Some(l) => l
    None => {
      guard !num.is_nan() && !num.is_inf() else {
        raise InvalidParams("Non-finite number has no JSON literal")
      }
      v.stringify()
    }
  }
  guard integer_key(lit, integer_only=false) is Some(canonical) else {
    raise InvalidParams("Invalid JSON number literal")
  }
  let dec = @json.parse(lit) catch {
    _ => raise InvalidParams("Invalid JSON number representation")
  }
  guard dec is Number(exp, ..) && !num.is_nan() && exp == num else {
    raise InvalidParams(
      "JSON number representation contradicts its numeric value",
    )
  }
  { wire: Json::number(num, repr=lit), canonical, }
}

///|
pub fn JsonNumber::from_literal(lit : String) -> JsonNumber raise MCPError {
  let p = @json.parse(lit) catch {
    _ => raise InvalidParams("Invalid JSON number literal")
  }
  guard p is Number(num, ..) else {
    raise InvalidParams("Expected a JSON number literal")
  }
  JsonNumber::from_json(Json::number(num, repr=lit))
}

///|
pub fn JsonNumber::from_double(v : Double) -> JsonNumber raise MCPError {
  JsonNumber::from_json(Json::number(v))
}

///|
pub fn JsonNumber::to_json(s : JsonNumber) -> Json {
  s.wire
}

///|
pub fn JsonNumber::as_double(s : JsonNumber) -> Double {
  match s.wire {
    Number(v, ..) => v
    _ => abort("JsonNumber always carries a JSON number")
  }
}

///|
pub fn JsonNumber::key(s : JsonNumber) -> String {
  s.canonical
}

///|
pub fn JsonNumber::compare(s : JsonNumber, o : JsonNumber) -> Int32 {
  decimal_key_compare(s.canonical, o.canonical)
}

///|
fn decimal_key_compare(l : String, r : String) -> Int32 {
  match (l == "0e0", r == "0e0") {
    (true, true) => 0
    (true, false) => if r[0] == '-' { 1 } else { -1 }
    (false, true) => if l[0] == '-' { -1 } else { 1 }
    (false, false) => {
      let (ln, ld, le) = decimal_key_parts(l)
      let (rn, rd, re) = decimal_key_parts(r)
      let _ = if ln != rn { return if ln { -1 } else { 1 } }
      let m = decimal_magnitude_compare(ld, le, rd, re)
      if ln {
        -m
      } else {
        m
      }
    }
  }
}

///|
fn decimal_key_parts(k : String) -> (Bool, String, @bigint.BigInt) {
  let neg = k[0] == '-'
  let s = if neg { 1 } else { 0 }
  let mut e = s
  while k[e] != 'e' {
    e += 1
  }
  (neg, k[s:e].to_owned(), try! @string.parse_bigint(k[e + 1:]))
}

///|
fn decimal_magnitude_compare(
  ld : String,
  le : @bigint.BigInt,
  rd : String,
  re : @bigint.BigInt,
) -> Int32 {
  let ls = le +
    @bigint.BigInt::from_int(@scalar.decimal_highest_place(ld.length()))
  let rs = re +
    @bigint.BigInt::from_int(@scalar.decimal_highest_place(rd.length()))
  let _ = if ls != rs { return if ls < rs { -1 } else { 1 } }
  let sh = if ld.length() < rd.length() { ld.length() } else { rd.length() }
  for i in 0..<sh {
    let _ = if ld[i] != rd[i] { return if ld[i] < rd[i] { -1 } else { 1 } }
  }
  @scalar.decimal_tail_order(ld.length(), rd.length())
}

///|
pub impl Eq for JsonNumber with fn equal(s, o) {
  s.canonical == o.canonical
}
