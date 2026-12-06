///|
pub(all) enum HeaderSchemaValidation {
  Valid(Array[(Array[String], String)])
  Invalid(String)
}

///|
pub fn validate_tool_header_schema(
  input_schema : Json,
) -> HeaderSchemaValidation {
  validate_header_schema_node(input_schema, path=[], in_properties=false)
}

///|
fn validate_header_schema_node(
  schema : Json,
  path~ : Array[String],
  in_properties~ : Bool,
) -> HeaderSchemaValidation {
  match schema {
    Object(o) => {
      let own : Array[(Array[String], String)] = []
      if in_properties {
        match o.get("x-mcp-header") {
          Some(String(hn)) => {
            let _ = if hn == "" {
              return Invalid("x-mcp-header value must be non-empty")
            }
            if !hn
              .iter()
              .all(c => {
                c is ('A'..<='Z' | 'a'..<='z' | '0'..<='9') ||
                "!#$%&'*+-.^_`|~".contains_char(c)
              }) {
              return Invalid(
                "x-mcp-header contains invalid token characters: " + hn,
              )
            }
            if !(o.get("type") is Some(String("integer" | "string" | "boolean"))) {
              return Invalid(
                "x-mcp-header can only annotate integer/string/boolean properties: " +
                path.join("."),
              )
            }
            own.push((path, hn))
          }
          Some(_) =>
            return Invalid(
              "x-mcp-header value must be a string: " + path.join("."),
            )
          None => ()
        }
      } else if o.contains("x-mcp-header") {
        return Invalid(
          "x-mcp-header must appear on a property: " + path.join("."),
        )
      }
      let disallowed = [
        "items", "oneOf", "anyOf", "allOf", "if", "then", "else", "$ref",
      ]
      for k, v in o {
        if k == "properties" {
          if v is Object(ps) {
            for pn, psch in ps {
              match
                validate_header_schema_node(
                  psch,
                  path=path + [pn],
                  in_properties=true,
                ) {
                Valid(es) => own.append(es)
                Invalid(m) => return Invalid(m)
              }
            }
          }
        } else if k != "x-mcp-header" {
          match validate_header_schema_node(v, path~, in_properties=false) {
            Valid(es) =>
              if es.length() > 0 {
                let p = es[0].0.join(".")
                if disallowed.contains(k) {
                  return Invalid(
                    "x-mcp-header cannot appear under '" +
                    k +
                    "' (must be via properties): " +
                    p,
                  )
                }
                return Invalid(
                  "x-mcp-header must be reachable through properties: " + p,
                )
              }
            Invalid(m) => return Invalid(m)
          }
        }
      }
      let seen : Map[String, Unit] = Map([])
      for e in own {
        let low = e.1.to_lower()
        let _ = if seen.contains(low) {
          return Invalid("duplicate x-mcp-header (case-insensitive): " + e.1)
        }
        seen[low] = ()
      }
      Valid(own)
    }
    Array(a) => {
      for item in a {
        match validate_header_schema_node(item, path~, in_properties=false) {
          Valid(es) =>
            if es.length() > 0 {
              return Invalid(
                "x-mcp-header cannot appear inside an array schema at path: " +
                path.join("."),
              )
            }
          Invalid(m) => return Invalid(m)
        }
      }
      Valid([])
    }
    _ => Valid([])
  }
}
