///|
#derive(Eq, Debug)
pub(all) enum CompletionReference {
  Prompt(name~ : String, title~ : String?, extensions~ : MapJ)
  Resource(uri~ : String, extensions~ : MapJ)
}

///|
pub fn CompletionReference::prompt(name : String, title? : String) -> Self {
  Prompt(name~, title~, extensions={})
}

///|
pub fn CompletionReference::resource(uri : String) -> Self {
  Resource(uri~, extensions={})
}

///|
pub fn CompletionReference::from_json(v : Json) -> Self raise Err {
  let f = w_obj(v)
  match w_str(f, "type") {
    "ref/prompt" =>
      Prompt(
        name=w_str(f, "name"),
        title=w_ostr(f, "title"),
        extensions=w_ext(f, ["type", "name", "title"]),
      )
    "ref/resource" =>
      Resource(uri=w_str(f, "uri"), extensions=w_ext(f, ["type", "uri"]))
    _ => raise InvalidParams("Unknown completion reference type")
  }
}

///|
pub impl ToJson for CompletionReference with fn to_json(s) {
  match s {
    Prompt(name~, title~, extensions~) => {
      let f = w_ext(extensions, ["type", "name", "title"])
      p2(f, "type", "ref/prompt", "name", js(name))
      w_pstr(f, "title", title)
      jo(f)
    }
    Resource(uri~, extensions~) => {
      let f = w_ext(extensions, ["type", "uri"])
      p2(f, "type", "ref/resource", "uri", js(uri))
      jo(f)
    }
  }
}

///|
#derive(Eq, Debug)
pub(all) struct CompletionArgument {
  name : String
  value : String
  extensions : MapJ
}

///|
pub fn CompletionArgument::new(name : String, value : String) -> Self {
  { name, value, extensions: {}, }
}

///|
#derive(Eq, Debug)
pub(all) struct CompletionContext {
  arguments : Map[String, String]?
  extensions : MapJ
}

///|
pub fn CompletionContext::new(arguments? : Map[String, String]) -> Self {
  { arguments, extensions: {}, }
}

///|
#derive(Eq, Debug)
pub(all) struct CompleteRequestParams {
  reference : CompletionReference
  argument : CompletionArgument
  context : CompletionContext?
  meta : MapJ?
  extensions : MapJ
}

///|
pub fn CompleteRequestParams::new(
  reference : CompletionReference,
  argument : CompletionArgument,
  context? : CompletionContext,
  meta? : MapJ,
) -> Self {
  { reference, argument, context, meta, extensions: {}, }
}

///|
pub fn CompleteRequestParams::from_json(v : Json) -> Self raise Err {
  let f = w_obj(v)
  let reference = CompletionReference::from_json(f.get("ref").unwrap_or(null))
  let arg = w_obj(f.get("argument").unwrap_or(null))
  let context = match f.get("context") {
    None => None
    Some(cv) => {
      let cf = w_obj(cv)
      let arguments = match cf.get("arguments") {
        None => None
        Some(av) => {
          let m : Map[String, String] = Map([])
          for k, val in w_obj(av) {
            m[k] = w_str({ "v": val }, "v")
          }
          Some(m)
        }
      }
      Some({ arguments, extensions: w_ext(cf, ["arguments"]), })
    }
  }
  let argument : CompletionArgument = {
    name: w_str(arg, "name"),
    value: w_str(arg, "value"),
    extensions: w_ext(arg, ["name", "value"]),
  }
  let meta = w_oobj(f, "_meta")
  let extensions = w_ext(f, ["ref", "argument", "context", "_meta"])
  { reference, argument, context, meta, extensions, }
}

///|
pub fn CompleteRequestParams::to_json(s : Self) -> Json {
  let f = w_ext(s.extensions, ["ref", "argument", "context", "_meta"])
  let arg = w_ext(s.argument.extensions, ["name", "value"])
  p2(arg, "name", js(s.argument.name), "value", js(s.argument.value))
  p2(f, "ref", Json(s.reference), "argument", jo(arg))
  if s.context is Some(ctx) {
    let cf = w_ext(ctx.extensions, ["arguments"])
    if ctx.arguments is Some(args) {
      let vs : MapJ = Map([])
      for k, v in args {
        vs[k] = js(v)
      }
      cf["arguments"] = jo(vs)
    }
    f["context"] = jo(cf)
  }
  w_pmeta(f, s.meta)
  jo(f)
}

///|
#derive(Eq, Debug)
pub(all) struct CompletionResult {
  values : ArrS
  total : JsonInteger?
  has_more : Bool?
  completion_extensions : MapJ
  metadata : ResultMetadata
}

///|
pub fn CompletionResult::new(
  values : ArrS,
  total? : Int32,
  has_more? : Bool,
  metadata~ : ResultMetadata = ResultMetadata::empty(),
) -> Self {
  let total = total.map(JsonInteger::from_int)
  let completion_extensions = Map([])
  { values, total, has_more, completion_extensions, metadata, }
}

///|
pub fn CompletionResult::from_json(v : Json) -> Self raise Err {
  let f = w_obj(v)
  let c = w_obj(f.get("completion").unwrap_or(null))
  let values = opt_p(w_ostrs(c, "values"), "Missing completion values")
  req_p(values.length() <= 100, "Completion values must not exceed 100 items")
  let (total, has_more) = (w_oint(c, "total"), w_obool(c, "hasMore"))
  let completion_extensions = w_ext(c, ["values", "total", "hasMore"])
  let metadata = ResultMetadata::from_json(v, body_fields=["completion"])
  { values, total, has_more, completion_extensions, metadata, }
}

///|
pub fn CompletionResult::to_json(s : Self) -> Json {
  let f = s.metadata.to_fields()
  let c = w_ext(s.completion_extensions, ["values", "total", "hasMore"])
  c.set("values", Json(s.values))
  w_pjson(c, "total", s.total.map(JsonInteger::to_json))
  w_pbool(c, "hasMore", s.has_more)
  f["completion"] = jo(c)
  jo(f)
}
