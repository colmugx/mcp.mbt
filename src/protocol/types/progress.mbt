///|
#derive(Debug)
pub(all) enum ProgressToken {
  String(String)
  Number(Double)
  ExactNumber(JsonNumber)
}

///|
pub fn ProgressToken::from_json(v : Json) -> Self raise Err {
  match v {
    String(s) => ProgressToken::String(s)
    Number(_, ..) => ProgressToken::ExactNumber(JsonNumber::from_json(v))
    _ => raise InvalidParams("Progress token must be a string or number")
  }
}

///|
pub fn ProgressToken::to_json(s : Self) -> Json {
  match s {
    String(v) => js(v)
    Number(v) => Json::number(v)
    ExactNumber(v) => v.to_json()
  }
}

///|
pub fn ProgressNotification::from_json(v : Json) -> Self raise Err {
  let f = w_obj(v)
  let progress_token = ProgressToken::from_json(
    opt_p(f.get("progressToken"), "Missing progressToken"),
  )
  let progress = w_num(f, "progress")
  let total = w_onum(f, "total")
  let message = w_ostr(f, "message")
  let extra_fields = w_ext(f, ["progressToken", "progress", "total", "message"])
  { progress_token, progress, total, message, extra_fields, }
}

///|
pub fn ProgressNotification::to_json(s : Self) -> Json {
  let f = s.extra_fields.copy()
  p2(
    f,
    "progressToken",
    s.progress_token.to_json(),
    "progress",
    s.progress.to_json(),
  )
  w_pjson(f, "total", s.total.map(JsonNumber::to_json))
  w_pstr(f, "message", s.message)
  jo(f)
}

///|
pub impl Eq for ProgressToken with fn equal(s, o) {
  match (s, o) {
    (String(a), String(b)) => a == b
    (String(_), _) | (_, String(_)) => false
    _ => {
      let l = JsonNumber::from_json(s.to_json()) catch { _ => return false }
      let r = JsonNumber::from_json(o.to_json()) catch { _ => return false }
      l == r
    }
  }
}
