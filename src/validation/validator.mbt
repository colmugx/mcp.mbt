///|
type Err = @types.MCPError

///|
pub struct CompiledSchema {
  priv plan : @schema.Schema
}

///|
pub fn CompiledSchema::compile(
  document : Json,
  label : String,
  resources? : Map[String, Json],
  base_uri? : String,
) -> CompiledSchema raise Err {
  let plan = @schema.Schema::compile(document, resources?, base_uri?) catch {
    e => raise @types.InvalidParams("Cannot compile " + label + ": \{Repr(e)}")
  }
  { plan, }
}

///|
pub fn CompiledSchema::check_input(s : Self, v : Json) -> Unit raise Err {
  s.check(v, "inputSchema", false)
}

///|
pub fn CompiledSchema::check_output(s : Self, v : Json) -> Unit raise Err {
  s.check(v, "outputSchema", true)
}

///|
fn schema_err(m : String, out : Bool) -> Err {
  if out {
    @types.InternalError(m)
  } else {
    @types.InvalidParams(m)
  }
}

///|
fn CompiledSchema::check(
  s : Self,
  v : Json,
  label : String,
  out : Bool,
) -> Unit raise Err {
  let valid = s.plan.valid(v) catch {
    @schema.EvaluationError::DepthLimit(_)
    | @schema.EvaluationError::InvalidNumber(..)
    | @schema.NumericError::InvalidNumber =>
      raise schema_err(
        label +
        ": instance exceeds the supported depth or numeric representation budget",
        out,
      )
    e => raise @types.InternalError(label + " evaluation failed: \{e}")
  }
  let _ = if valid { return }
  let faults = s.plan.faults(v) catch {
    e => raise @types.InternalError(label + " diagnostics failed: \{e}")
  }
  guard faults.get(0) is Some(f) else {
    raise @types.InternalError(label + ": boolean/diagnostic disagreement")
  }
  raise schema_err(
    label +
    " mismatch at " +
    f.instance_path +
    " (" +
    f.keyword +
    "): " +
    f.message,
    out,
  )
}
