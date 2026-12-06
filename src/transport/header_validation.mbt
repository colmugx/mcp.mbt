///|
fn decode_mirrored_header(v : String) -> Result[String, String] {
  if looks_like_sentinel(v) {
    match decode_base64_sentinel(v) {
      Some(d) => Ok(d)
      None => Err("Malformed Base64 header value")
    }
  } else if is_header_safe(v) {
    Ok(v)
  } else {
    Err("Header value requires Base64 encoding")
  }
}

///|
fn argument_at_path(args : Json, path : Array[String]) -> Json? {
  for k in path; cur = Some(args) {
    continue if cur is Some(Object(f)) { f.get(k) } else { None }
  } nobreak {
    cur
  }
}

///|
pub fn validate_tool_parameter_headers(
  input_schema : Json,
  arguments : Json,
  headers : Array[(String, String)],
) -> Result[Unit, String] {
  let bindings = match validate_tool_header_schema(input_schema) {
    Valid(b) => b
    Invalid(r) => return Err("Invalid tool header schema: " + r)
  }
  let sup : Map[String, Array[String]] = Map([])
  for kv in headers {
    let n = kv.0.to_lower()
    match sup.get(n) {
      Some(vs) => vs.push(kv.1)
      None => sup[n] = [kv.1]
    }
  }
  for b in bindings {
    let name = "mcp-param-" + b.1.to_lower()
    match (argument_at_path(arguments, b.0), sup.get(name)) {
      (None, None) | (Some(Null), None) => ()
      (None, Some(_)) | (Some(Null), Some(_)) =>
        return Err(
          "Unexpected " + name + " header for an absent or null argument",
        )
      (Some(_), None) => return Err("Missing required " + name + " header")
      (Some(v), Some(vs)) => {
        let _ = if vs.length() != 1 {
          return Err("Duplicate " + name + " header")
        }
        let dec = match decode_mirrored_header(vs[0]) {
          Ok(d) => d
          Err(r) => return Err(name + ": " + r)
        }
        let ok = match v {
          String(e) => dec == e
          True => dec == "true"
          False => dec == "false"
          Number(_, ..) =>
            @validation.is_safe_integer(v) &&
            (try @validation.parse_json(dec) catch {
              _ => false
            } noraise {
              a =>
                @validation.is_safe_integer(a) && @validation.json_equal(a, v)
            })
          _ => false
        }
        let _ = if !ok {
          return Err(name + " header does not match body argument")
        }
      }
    }
  }
  Ok(())
}
