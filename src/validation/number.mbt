///|
pub fn is_safe_integer(v : Json) -> Bool {
  guard v is Number(n, ..) &&
    !n.is_nan() &&
    !n.is_inf() &&
    n >= -9007199254740991 &&
    n <= 9007199254740991 else {
    return false
  }
  match @schema.ExactNumber::of_json(v) {
    Some(num) => num.is_integer() catch { _ => false }
    None => false
  }
}
