///|
priv struct ToolEntry {
  definition : ToolDefinition
  input_validator : @validation.CompiledSchema
  output_validator : @validation.CompiledSchema?
  handler : ToolH
}

///|
struct ToolRegistry {
  tools : Map[String, ToolEntry]
  mut sorted_definitions : Array[ToolDefinition]
  mut sorted_definition_jsons : Array[Json]
  mut sorted_definition_jsons_valid : Bool
  mut sorted_definitions_valid : Bool
  mut cached_list_result : String
  mut last_list_req : String
  mut last_list_resp : String
}

///|
fn ToolRegistry::ToolRegistry() -> ToolRegistry {
  let (tools, sorted_definitions, sorted_definition_jsons) = (Map([]), [], [])
  let (sorted_definition_jsons_valid, sorted_definitions_valid) = (true, true)
  let (cached_list_result, last_list_req, last_list_resp) = ("", "", "")
  {
    tools,
    sorted_definitions,
    sorted_definition_jsons,
    sorted_definition_jsons_valid,
    sorted_definitions_valid,
    cached_list_result,
    last_list_req,
    last_list_resp,
  }
}

///|
fn ToolRegistry::register(
  s : Self,
  name : String,
  description : String,
  input_schema : Json,
  h : ToolH,
) -> Unit raise Err {
  s.register_definition(
    ToolDefinition::new(name, input_schema, description~),
    h,
  )
}

///|
fn ToolRegistry::register_definition(
  s : Self,
  definition : ToolDefinition,
  handler : ToolH,
  schema_resources? : MapJ,
  input_base_uri? : String,
  output_base_uri? : String,
) -> Unit raise Err {
  let def = ToolDefinition::from_json(
    @validation.owned_json(definition.to_json()),
  )
  let _ = if @transport.validate_tool_header_schema(def.input_schema)
    is Invalid(r) {
    raise @types.InvalidParams("Invalid tool header schema: " + r)
  }
  let input_validator = @validation.CompiledSchema::compile(
    def.input_schema,
    "inputSchema",
    resources?=schema_resources,
    base_uri?=input_base_uri,
  )
  let output_validator = def.output_schema.map(sc => {
    @validation.CompiledSchema::compile(
      sc,
      "outputSchema",
      resources?=schema_resources,
      base_uri?=output_base_uri,
    )
  })
  s.tools[def.name] = {
    definition: def,
    input_validator,
    output_validator,
    handler,
  }
  s.sorted_definitions_valid = false
  s.sorted_definition_jsons_valid = false
  s.cached_list_result = ""
  s.last_list_req = ""
  s.last_list_resp = ""
}

///|
fn ToolRegistry::list_tools(s : Self) -> Array[ToolDefinition] {
  if !s.sorted_definitions_valid {
    let es = Array::from_iter(s.tools.values())
    es.sort_by((a, b) => a.definition.name.compare(b.definition.name))
    s.sorted_definitions = es.map(e => e.definition)
    s.sorted_definitions_valid = true
  }
  s.sorted_definitions.copy()
}

///|
fn ToolRegistry::list_tool_jsons(s : Self) -> Array[Json] {
  if !s.sorted_definition_jsons_valid {
    s.sorted_definition_jsons = s.list_tools().map(ToolDefinition::to_json)
    s.sorted_definition_jsons_valid = true
  }
  s.sorted_definition_jsons.copy()
}

///|
async fn ToolRegistry::call_tool(
  s : Self,
  name : String,
  ctx : Ctx,
  params : Json,
) -> ToolCallOutcome {
  guard s.tools.get(name) is Some(e) else {
    raise @types.InvalidParams("Tool not found: " + name)
  }
  e.input_validator.check_input(params)
  ctx.cancellation_token.throw_if_cancelled()
  let res = (e.handler)(ctx, params)
  ctx.cancellation_token.throw_if_cancelled()
  let out = match res {
    Ok(o) => o
    Err(err) => raise err
  }
  if out is @tool.Complete(r) &&
    r.is_error != Some(true) &&
    e.output_validator is Some(v) {
    guard r.structured_content is Some(val) else {
      raise @types.InternalError(
        "Tool declared outputSchema but successful result has no structuredContent",
      )
    }
    v.check_output(val)
  }
  out
}
