///|
fn check_elicitation_schema(value : Json) -> Unit raise Err {
  let root = w_obj(value)
  req_p(
    root.get("type") is Some(String("object")),
    "Elicitation requestedSchema.type must be object",
  )
  ignore((w_ostr(root, "$schema"), w_ostrs(root, "required")))
  let props = opt_p(
    w_oobj(root, "properties"),
    "Elicitation requestedSchema requires properties",
  )
  let chk_opts = (f : MapJ, k : String) => {
    guard f.get(k) is Some(Array(os)) else {
      raise InvalidParams("Elicitation '" + k + "' must be an array")
    }
    for o in os {
      let of = w_obj(o)
      ignore((w_str(of, "const"), w_str(of, "title")))
    }
  }
  for _, prop in props {
    let pf = w_obj(prop)
    ignore((w_ostr(pf, "title"), w_ostr(pf, "description")))
    match w_str(pf, "type") {
      "string" => {
        ignore((w_ostr(pf, "default"), w_onum(pf, "minLength")))
        ignore(
          (
            w_onum(pf, "maxLength"),
            w_ostrs(pf, "enum"),
            w_ostrs(pf, "enumNames"),
          ),
        )
        let _ = if w_ostr(pf, "format") is Some(fmt) &&
          !(fmt is ("email" | "uri" | "date" | "date-time")) {
          raise InvalidParams("Invalid elicitation string format")
        }
        let _ = if pf.contains("oneOf") { chk_opts(pf, "oneOf") }
      }
      "number" | "integer" =>
        ignore(
          (w_onum(pf, "minimum"), w_onum(pf, "maximum"), w_onum(pf, "default")),
        )
      "boolean" => ignore(w_obool(pf, "default"))
      "array" => {
        ignore(
          (
            w_onum(pf, "minItems"),
            w_onum(pf, "maxItems"),
            w_ostrs(pf, "default"),
          ),
        )
        let it = opt_p(
          w_oobj(pf, "items"),
          "Elicitation multi-select requires items",
        )
        if it.contains("anyOf") {
          chk_opts(it, "anyOf")
        } else {
          req_p(
            it.get("type") is Some(String("string")) &&
            w_ostrs(it, "enum") is Some(_),
            "Elicitation multi-select requires string enum items",
          )
        }
      }
      _ =>
        raise InvalidParams(
          "Elicitation properties must be primitive or multi-select enums",
        )
    }
  }
}
