///|
fn cap_omap(f : MapJ, k : String) -> MapJ? raise Err {
  let vs = w_oobj(f, k)
  if vs is Some(vs) {
    for n, v in vs {
      req_p(v is Object(_), "Capability '\{k}.\{n}' must be an object")
    }
  }
  vs
}

///|
fn cap_pobj(f : MapJ, k : String, v : MapJ?) -> Unit {
  let _ = if v is Some(m) { f.set(k, jo(m.copy())) }
}

///|
let ccap_k : ArrS = [
  "experimental", "roots", "sampling", "elicitation", "extensions",
]

///|
let scap_k : ArrS = [
  "experimental", "logging", "completions", "tools", "resources", "prompts", "extensions",
]

///|
pub fn ClientCapabilities::new(
  experimental? : MapJ,
  roots? : RootCapabilities,
  sampling? : SamplingCapabilities,
  elicitation? : ElicitationCapabilities,
  extensions? : MapJ,
) -> Self {
  let extra_fields = Map([])
  { experimental, roots, sampling, elicitation, extensions, extra_fields, }
}

///|
pub fn ClientCapabilities::from_json(v : Json) -> Self raise Err {
  let f = w_obj(v)
  let _ = if f.is_empty() { return ClientCapabilities::new() }
  let experimental = cap_omap(f, "experimental")
  let extensions = cap_omap(f, "extensions")
  let roots = f.get("roots").map(RootCapabilities::from_json)
  let extra_fields = w_ext(f, ccap_k)
  let sampling = f.get("sampling").map(SamplingCapabilities::from_json)
  let elicitation = f.get("elicitation").map(ElicitationCapabilities::from_json)
  { experimental, roots, sampling, elicitation, extensions, extra_fields, }
}

///|
pub fn ClientCapabilities::to_json(s : Self) -> Json {
  let f = w_ext(s.extra_fields, ccap_k)
  cap_pobj(f, "experimental", s.experimental)
  cap_pobj(f, "extensions", s.extensions)
  w_put(f, "roots", s.roots)
  w_put(f, "sampling", s.sampling)
  w_put(f, "elicitation", s.elicitation)
  jo(f)
}

///|
pub fn RootCapabilities::new(list_changed? : Bool) -> Self {
  { list_changed, extra_fields: {}, }
}

///|
pub fn RootCapabilities::from_json(v : Json) -> Self raise Err {
  let f = w_obj(v)
  {
    list_changed: w_obool(f, "listChanged"),
    extra_fields: w_ext(f, ["listChanged"]),
  }
}

///|
pub impl ToJson for RootCapabilities with fn to_json(s) {
  let f = w_ext(s.extra_fields, ["listChanged"])
  w_pbool(f, "listChanged", s.list_changed)
  jo(f)
}

///|
pub fn SamplingCapabilities::new(context? : MapJ, tools? : MapJ) -> Self {
  { context, tools, extra_fields: {}, }
}

///|
pub fn SamplingCapabilities::from_json(v : Json) -> Self raise Err {
  let f = w_obj(v)
  let (context, tools) = (w_oobj(f, "context"), w_oobj(f, "tools"))
  { context, tools, extra_fields: w_ext(f, ["context", "tools"]), }
}

///|
pub impl ToJson for SamplingCapabilities with fn to_json(s) {
  let f = w_ext(s.extra_fields, ["context", "tools"])
  ignore((cap_pobj(f, "context", s.context), cap_pobj(f, "tools", s.tools)))
  jo(f)
}

///|
pub fn ElicitationCapabilities::new(form? : MapJ, url? : MapJ) -> Self {
  { form, url, extra_fields: {}, }
}

///|
pub fn ElicitationCapabilities::from_json(v : Json) -> Self raise Err {
  let f = w_obj(v)
  let (form, url) = (w_oobj(f, "form"), w_oobj(f, "url"))
  { form, url, extra_fields: w_ext(f, ["form", "url"]), }
}

///|
pub impl ToJson for ElicitationCapabilities with fn to_json(s) {
  let f = w_ext(s.extra_fields, ["form", "url"])
  ignore((cap_pobj(f, "form", s.form), cap_pobj(f, "url", s.url)))
  jo(f)
}

///|
pub fn ServerCapabilities::new(
  experimental? : MapJ,
  logging? : MapJ,
  completions? : MapJ,
  tools? : ToolCapabilities,
  resources? : ResourceCapabilities,
  prompts? : PromptCapabilities,
  extensions? : MapJ,
) -> Self {
  {
    experimental,
    logging,
    completions,
    tools,
    resources,
    prompts,
    extensions,
    extra_fields: Map([]),
  }
}

///|
pub fn ServerCapabilities::from_json(v : Json) -> Self raise Err {
  let f = w_obj(v)
  let experimental = cap_omap(f, "experimental")
  let extensions = cap_omap(f, "extensions")
  let (logging, completions) = (w_oobj(f, "logging"), w_oobj(f, "completions"))
  {
    experimental,
    logging,
    completions,
    tools: f.get("tools").map(ToolCapabilities::from_json),
    resources: f.get("resources").map(ResourceCapabilities::from_json),
    prompts: f.get("prompts").map(PromptCapabilities::from_json),
    extensions,
    extra_fields: w_ext(f, scap_k),
  }
}

///|
pub fn ServerCapabilities::to_json(s : Self) -> Json {
  let f = w_ext(s.extra_fields, scap_k)
  cap_pobj(f, "experimental", s.experimental)
  cap_pobj(f, "logging", s.logging)
  cap_pobj(f, "completions", s.completions)
  cap_pobj(f, "extensions", s.extensions)
  w_put(f, "tools", s.tools)
  w_put(f, "resources", s.resources)
  w_put(f, "prompts", s.prompts)
  jo(f)
}

///|
pub fn ToolCapabilities::new(list_changed? : Bool) -> Self {
  { list_changed, extra_fields: {}, }
}

///|
pub fn ToolCapabilities::from_json(v : Json) -> Self raise Err {
  let f = w_obj(v)
  {
    list_changed: w_obool(f, "listChanged"),
    extra_fields: w_ext(f, ["listChanged"]),
  }
}

///|
pub impl ToJson for ToolCapabilities with fn to_json(s) {
  let f = w_ext(s.extra_fields, ["listChanged"])
  w_pbool(f, "listChanged", s.list_changed)
  jo(f)
}

///|
pub fn PromptCapabilities::new(list_changed? : Bool) -> Self {
  { list_changed, extra_fields: {}, }
}

///|
pub fn PromptCapabilities::from_json(v : Json) -> Self raise Err {
  let f = w_obj(v)
  {
    list_changed: w_obool(f, "listChanged"),
    extra_fields: w_ext(f, ["listChanged"]),
  }
}

///|
pub impl ToJson for PromptCapabilities with fn to_json(s) {
  let f = w_ext(s.extra_fields, ["listChanged"])
  w_pbool(f, "listChanged", s.list_changed)
  jo(f)
}

///|
pub fn ResourceCapabilities::new(
  subscribe? : Bool,
  list_changed? : Bool,
) -> Self {
  { subscribe, list_changed, extra_fields: {}, }
}

///|
pub fn ResourceCapabilities::from_json(v : Json) -> Self raise Err {
  let f = w_obj(v)
  let subscribe = w_obool(f, "subscribe")
  {
    subscribe,
    list_changed: w_obool(f, "listChanged"),
    extra_fields: w_ext(f, ["subscribe", "listChanged"]),
  }
}

///|
pub impl ToJson for ResourceCapabilities with fn to_json(s) {
  let f = w_ext(s.extra_fields, ["subscribe", "listChanged"])
  w_pbool(f, "subscribe", s.subscribe)
  w_pbool(f, "listChanged", s.list_changed)
  jo(f)
}
