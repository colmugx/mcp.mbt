///|
#derive(Debug, Eq)
pub(all) enum ElicitationAction {
  Accept
  Decline
  Cancel
}

///|
#derive(Debug)
pub(all) enum ElicitationValue {
  String(String)
  Number(Double)
  ExactNumber(JsonNumber)
  Boolean(Bool)
  Strings(ArrS)
}

///|
pub fn ElicitationAction::from_json(v : Json) -> Self raise Err {
  match v {
    String("accept") => Accept
    String("decline") => Decline
    String("cancel") => Cancel
    _ => raise InvalidParams("Invalid elicitation action")
  }
}

///|
pub impl ToJson for ElicitationAction with fn to_json(s) {
  js(
    if s is Accept {
      "accept"
    } else if s is Decline {
      "decline"
    } else {
      "cancel"
    },
  )
}

///|
pub fn ElicitationValue::from_json(v : Json) -> Self raise Err {
  match v {
    String(s) => ElicitationValue::String(s)
    Number(_, ..) => ElicitationValue::ExactNumber(JsonNumber::from_json(v))
    True => ElicitationValue::Boolean(true)
    False => ElicitationValue::Boolean(false)
    Array(vs) => ElicitationValue::Strings(vs.map(x => w_str({ "s": x }, "s")))
    _ => raise InvalidParams("Invalid elicitation content value")
  }
}

///|
pub fn ElicitationValue::to_json(s : Self) -> Json {
  match s {
    String(v) => js(v)
    Number(v) => Json::number(v)
    ExactNumber(v) => v.to_json()
    Boolean(v) => Json::boolean(v)
    Strings(vs) => Json(vs)
  }
}

///|
pub impl Eq for ElicitationValue with fn equal(s, o) {
  match (s, o) {
    (String(a), String(b)) => a == b
    (Boolean(a), Boolean(b)) => a == b
    (Strings(a), Strings(b)) => a == b
    (Number(_), _) | (_, Number(_)) => {
      let l = JsonNumber::from_json(s.to_json()) catch { _ => return false }
      let r = JsonNumber::from_json(o.to_json()) catch { _ => return false }
      l == r
    }
    (ExactNumber(a), ExactNumber(b)) => a == b
    _ => false
  }
}

///|
pub fn ElicitationRequest::form(
  message : String,
  requested_schema : Json,
  explicit_mode~ : Bool = false,
  meta? : MapJ,
) -> Self {
  Form(message, requested_schema~, explicit_mode~, meta~, extensions={})
}

///|
pub fn ElicitationRequest::url(
  message : String,
  url : String,
  elicitation_id? : String,
  meta? : MapJ,
) -> Self {
  Url(message, url~, elicitation_id~, meta~, extensions={})
}

///|
pub fn ElicitationRequest::from_json(v : Json) -> Self raise Err {
  let f = w_obj(v)
  let (msg, meta) = (w_str(f, "message"), w_oobj(f, "_meta"))
  match f.get("mode") {
    None | Some(String("form")) => {
      guard f.get("requestedSchema") is Some(Object(sc)) &&
        sc.get("type") is Some(String("object")) else {
        raise InvalidParams(
          "Elicitation form requestedSchema must have an object root",
        )
      }
      let requested_schema = jo(sc.copy())
      check_elicitation_schema(requested_schema)
      Form(
        msg,
        requested_schema~,
        explicit_mode=f.contains("mode"),
        meta~,
        extensions=w_ext(f, ["message", "requestedSchema", "mode", "_meta"]),
      )
    }
    Some(String("url")) => {
      let url = w_str(f, "url")
      req_p(
        valid_elicitation_url(url),
        "Elicitation URL must be a valid absolute URL",
      )
      let extensions = w_ext(f, [
        "message", "mode", "url", "elicitationId", "_meta",
      ])
      Url(
        msg,
        url~,
        elicitation_id=w_ostr(f, "elicitationId"),
        meta~,
        extensions~,
      )
    }
    _ => raise InvalidParams("Elicitation mode must be form or url")
  }
}

///|
pub fn ElicitationRequest::to_json(s : Self) -> Json {
  match s {
    Form(msg, requested_schema~, explicit_mode~, meta~, extensions~) => {
      let f = w_ext(extensions, ["message", "requestedSchema", "mode", "_meta"])
      p2(f, "message", js(msg), "requestedSchema", requested_schema)
      let _ = if explicit_mode { f["mode"] = "form" }
      w_pmeta(f, meta)
      jo(f)
    }
    Url(msg, url~, elicitation_id~, meta~, extensions~) => {
      let f = w_ext(extensions, [
        "message", "mode", "url", "elicitationId", "_meta",
      ])
      ignore((p2(f, "message", js(msg), "mode", "url"), f.set("url", js(url))))
      ignore((w_pstr(f, "elicitationId", elicitation_id), w_pmeta(f, meta)))
      jo(f)
    }
  }
}

///|
pub fn ElicitationResult::new(
  action : ElicitationAction,
  content? : Map[String, ElicitationValue],
) -> Self {
  { action, content, extensions: {}, }
}

///|
pub fn ElicitationResult::from_json(v : Json) -> Self raise Err {
  let f = w_obj(v)
  let action = ElicitationAction::from_json(
    opt_p(f.get("action"), "Missing elicitation action"),
  )
  let content = match f.get("content") {
    None => None
    Some(cv) => {
      let d : Map[String, ElicitationValue] = Map([])
      for k, val in w_obj(cv) {
        d[k] = ElicitationValue::from_json(val)
      }
      Some(d)
    }
  }
  { action, content, extensions: w_ext(f, ["action", "content"]), }
}

///|
pub fn ElicitationResult::to_json(s : Self) -> Json {
  let f = w_ext(s.extensions, ["action", "content"])
  f["action"] = Json(s.action)
  if s.content is Some(c) {
    let vs : MapJ = Map([])
    for k, v in c {
      vs[k] = v.to_json()
    }
    f["content"] = jo(vs)
  }
  jo(f)
}
