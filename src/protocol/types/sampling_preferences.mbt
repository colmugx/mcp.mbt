///|
#derive(Debug, Eq)
pub(all) struct ModelHint {
  name : String?
  extensions : MapJ
}

///|
#derive(Debug, Eq)
pub(all) struct ModelPreferences {
  hints : Array[ModelHint]?
  cost_priority : JsonNumber?
  speed_priority : JsonNumber?
  intelligence_priority : JsonNumber?
  extensions : MapJ
}

///|
#derive(Debug, Eq)
pub(all) enum SamplingContext {
  NoContext
  ThisServer
  AllServers
}

///|
#derive(Debug, Eq)
pub(all) enum ToolChoiceMode {
  Auto
  Required
  Disabled
}

///|
#derive(Debug, Eq)
pub(all) struct ToolChoice {
  mode : ToolChoiceMode?
  extensions : MapJ
}

///|
pub fn ModelHint::new(name? : String) -> Self {
  { name, extensions: {}, }
}

///|
pub fn ModelHint::from_json(v : Json) -> Self raise Err {
  let f = w_obj(v)
  { name: w_ostr(f, "name"), extensions: w_ext(f, ["name"]), }
}

///|
pub impl ToJson for ModelHint with fn to_json(s) {
  let f = w_ext(s.extensions, ["name"])
  w_pstr(f, "name", s.name)
  jo(f)
}

///|
pub fn ModelPreferences::new(
  hints? : Array[ModelHint],
  cost_priority? : Double,
  speed_priority? : Double,
  intelligence_priority? : Double,
) -> Self raise {
  let cost_priority = cost_priority.map(JsonNumber::from_double)
  let speed_priority = speed_priority.map(JsonNumber::from_double)
  let intelligence_priority = intelligence_priority.map(JsonNumber::from_double)
  let extensions = Map([])
  { hints, cost_priority, speed_priority, intelligence_priority, extensions, }
}

///|
fn samp_pri(f : MapJ, k : String) -> JsonNumber? raise Err {
  let v = w_onum(f, k)
  let _ = if v is Some(n) {
    req_p(exact_unit_range(n.key()), "Sampling '\{k}' must be between 0 and 1")
  }
  v
}

///|
let mp_k : ArrS = [
  "hints", "costPriority", "speedPriority", "intelligencePriority",
]

///|
pub fn ModelPreferences::from_json(v : Json) -> Self raise Err {
  let f = w_obj(v)
  let hints = w_oarr(f, "hints", ModelHint::from_json)
  let cost_priority = samp_pri(f, "costPriority")
  let speed_priority = samp_pri(f, "speedPriority")
  let intelligence_priority = samp_pri(f, "intelligencePriority")
  let extensions = w_ext(f, mp_k)
  { hints, cost_priority, speed_priority, intelligence_priority, extensions, }
}

///|
pub impl ToJson for ModelPreferences with fn to_json(s) {
  let f = w_ext(s.extensions, mp_k)
  w_put(f, "hints", s.hints)
  w_pjson(f, "costPriority", s.cost_priority.map(JsonNumber::to_json))
  w_pjson(f, "speedPriority", s.speed_priority.map(JsonNumber::to_json))
  w_pjson(
    f,
    "intelligencePriority",
    s.intelligence_priority.map(JsonNumber::to_json),
  )
  jo(f)
}

///|
pub fn SamplingContext::from_json(v : Json) -> Self raise Err {
  match v {
    String("none") => NoContext
    String("thisServer") => ThisServer
    String("allServers") => AllServers
    _ => raise InvalidParams("Invalid sampling includeContext")
  }
}

///|
pub impl ToJson for SamplingContext with fn to_json(s) {
  js(
    if s is NoContext {
      "none"
    } else if s is ThisServer {
      "thisServer"
    } else {
      "allServers"
    },
  )
}

///|
pub fn ToolChoiceMode::from_json(v : Json) -> Self raise Err {
  match v {
    String("auto") => Auto
    String("required") => Required
    String("none") => ToolChoiceMode::Disabled
    _ => raise InvalidParams("Invalid sampling tool choice mode")
  }
}

///|
pub impl ToJson for ToolChoiceMode with fn to_json(s) {
  js(
    if s is Auto {
      "auto"
    } else if s is Required {
      "required"
    } else {
      "none"
    },
  )
}

///|
pub fn ToolChoice::new(mode? : ToolChoiceMode) -> Self {
  { mode, extensions: {}, }
}

///|
pub fn ToolChoice::from_json(v : Json) -> Self raise Err {
  let f = w_obj(v)
  {
    mode: f.get("mode").map(ToolChoiceMode::from_json),
    extensions: w_ext(f, ["mode"]),
  }
}

///|
pub fn ToolChoice::to_json(s : Self) -> Json {
  let f = w_ext(s.extensions, ["mode"])
  w_put(f, "mode", s.mode)
  jo(f)
}
