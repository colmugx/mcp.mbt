///|
#derive(Debug, Eq)
pub(all) struct ToolAnnotations {
  title : String?
  read_only_hint : Bool?
  destructive_hint : Bool?
  idempotent_hint : Bool?
  open_world_hint : Bool?
  extensions : MapJ
}

///|
pub fn ToolAnnotations::new(
  title? : String,
  read_only_hint? : Bool,
  destructive_hint? : Bool,
  idempotent_hint? : Bool,
  open_world_hint? : Bool,
) -> Self {
  {
    title,
    read_only_hint,
    destructive_hint,
    idempotent_hint,
    open_world_hint,
    extensions: Map([]),
  }
}

///|
let ta_k : ArrS = [
  "title", "readOnlyHint", "destructiveHint", "idempotentHint", "openWorldHint",
]

///|
pub fn ToolAnnotations::from_json(v : Json) -> Self raise Err {
  let f = w_obj(v)
  let (title, read_only_hint) = (w_ostr(f, "title"), w_obool(f, "readOnlyHint"))
  {
    title,
    read_only_hint,
    destructive_hint: w_obool(f, "destructiveHint"),
    idempotent_hint: w_obool(f, "idempotentHint"),
    open_world_hint: w_obool(f, "openWorldHint"),
    extensions: w_ext(f, ta_k),
  }
}

///|
pub fn ToolAnnotations::to_json(s : Self) -> Json {
  let f = w_ext(s.extensions, ta_k)
  w_pstr(f, "title", s.title)
  w_pbool(f, "readOnlyHint", s.read_only_hint)
  w_pbool(f, "destructiveHint", s.destructive_hint)
  w_pbool(f, "idempotentHint", s.idempotent_hint)
  w_pbool(f, "openWorldHint", s.open_world_hint)
  jo(f)
}

///|
#derive(Debug, Eq)
pub(all) struct ToolDefinition {
  name : String
  title : String?
  description : String?
  input_schema : Json
  output_schema : Json?
  annotations : ToolAnnotations?
  icons : Array[Icon]?
  meta : MapJ?
  extensions : MapJ
}

///|
pub fn ToolDefinition::new(
  name : String,
  input_schema : Json,
  title? : String,
  description? : String,
  output_schema? : Json,
  annotations? : ToolAnnotations,
  icons? : Array[Icon],
  meta? : MapJ,
) -> Self {
  {
    name,
    title,
    description,
    input_schema,
    output_schema,
    annotations,
    icons,
    meta,
    extensions: Map([]),
  }
}

///|
let td_k : ArrS = [
  "name", "title", "description", "inputSchema", "outputSchema", "annotations", "icons",
  "_meta",
]

///|
pub fn ToolDefinition::from_json(v : Json) -> Self raise Err {
  let f = w_obj(v)
  let sc = opt_p(
    w_oobj(f, "inputSchema"),
    "Missing or invalid tool inputSchema object",
  )
  req_p(
    sc.get("type") is Some(String("object")),
    "Tool inputSchema must have type 'object'",
  )
  ignore(w_ostr(sc, "$schema"))
  let output_schema = w_oobj(f, "outputSchema").map(osc => {
    ignore(w_ostr(osc, "$schema"))
    jo(osc)
  })
  {
    name: w_str(f, "name"),
    title: w_ostr(f, "title"),
    description: w_ostr(f, "description"),
    input_schema: jo(sc),
    output_schema,
    annotations: f.get("annotations").map(ToolAnnotations::from_json),
    icons: w_oarr(f, "icons", Icon::from_json),
    meta: w_oobj(f, "_meta"),
    extensions: w_ext(f, td_k),
  }
}

///|
pub impl ToJson for ToolDefinition with fn to_json(s) {
  let f = w_ext(s.extensions, td_k)
  p2(f, "name", js(s.name), "inputSchema", s.input_schema)
  ps2(f, "title", s.title, "description", s.description)
  w_pjson(f, "outputSchema", s.output_schema)
  w_pjson(f, "annotations", s.annotations.map(ToolAnnotations::to_json))
  ignore((w_put(f, "icons", s.icons), w_pmeta(f, s.meta)))
  jo(f)
}
