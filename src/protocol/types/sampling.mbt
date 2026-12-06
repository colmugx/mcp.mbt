///|
pub fn SamplingMessage::new(
  role : Role,
  content : SamplingContent,
  meta? : MapJ,
) -> Self {
  { role, content, meta, extensions: {}, }
}

///|
pub fn SamplingMessage::from_json(v : Json) -> Self raise Err {
  let f = w_obj(v)
  let role = Role::from_json(opt_p(f.get("role"), "Missing sampling role"))
  let content = SamplingContent::from_json(
    opt_p(f.get("content"), "Missing sampling content"),
  )
  {
    role,
    content,
    meta: w_oobj(f, "_meta"),
    extensions: w_ext(f, ["role", "content", "_meta"]),
  }
}

///|
pub impl ToJson for SamplingMessage with fn to_json(s) {
  let f = w_ext(s.extensions, ["role", "content", "_meta"])
  p2(f, "role", Json(s.role), "content", Json(s.content))
  w_pmeta(f, s.meta)
  jo(f)
}

///|
pub fn CreateMessageRequest::new(
  messages : Array[SamplingMessage],
  max_tokens : Int32,
  model_preferences? : ModelPreferences,
  system_prompt? : String,
  include_context? : SamplingContext,
  temperature? : Double,
  stop_sequences? : ArrS,
  metadata? : MapJ,
  tools? : Array[ToolDefinition],
  tool_choice? : ToolChoice,
) -> Self raise {
  {
    messages,
    max_tokens: JsonInteger::from_int(max_tokens),
    model_preferences,
    system_prompt,
    include_context,
    temperature: temperature.map(JsonNumber::from_double),
    stop_sequences,
    metadata,
    tools,
    tool_choice,
    extensions: {},
  }
}

///|
let cm_req_k : ArrS = [
  "messages", "maxTokens", "modelPreferences", "systemPrompt", "includeContext",
  "temperature", "stopSequences", "metadata", "tools", "toolChoice",
]

///|
pub fn CreateMessageRequest::from_json(v : Json) -> Self raise Err {
  let f = w_obj(v)
  let messages = w_arr(f, "messages", SamplingMessage::from_json)
  let max_tokens = w_int(f, "maxTokens")
  let system_prompt = w_ostr(f, "systemPrompt")
  let temperature = w_onum(f, "temperature")
  let stop_sequences = w_ostrs(f, "stopSequences")
  let metadata = w_oobj(f, "metadata")
  let tools = w_oarr(f, "tools", ToolDefinition::from_json)
  let extensions = w_ext(f, cm_req_k)
  let model_preferences = f
    .get("modelPreferences")
    .map(ModelPreferences::from_json)
  {
    messages,
    max_tokens,
    model_preferences,
    system_prompt,
    include_context: f.get("includeContext").map(SamplingContext::from_json),
    temperature,
    stop_sequences,
    metadata,
    tools,
    tool_choice: f.get("toolChoice").map(ToolChoice::from_json),
    extensions,
  }
}

///|
pub fn CreateMessageRequest::to_json(s : Self) -> Json {
  let f = w_ext(s.extensions, cm_req_k)
  p2(f, "messages", Json(s.messages), "maxTokens", s.max_tokens.to_json())
  w_put(f, "modelPreferences", s.model_preferences)
  w_pstr(f, "systemPrompt", s.system_prompt)
  w_put(f, "includeContext", s.include_context)
  w_pjson(f, "temperature", s.temperature.map(JsonNumber::to_json))
  w_put(f, "stopSequences", s.stop_sequences)
  cap_pobj(f, "metadata", s.metadata)
  w_put(f, "tools", s.tools)
  w_pjson(f, "toolChoice", s.tool_choice.map(ToolChoice::to_json))
  jo(f)
}

///|
pub fn CreateMessageResult::new(
  role : Role,
  model : String,
  content : SamplingContent,
  stop_reason? : String,
  meta? : MapJ,
) -> Self {
  { role, model, content, stop_reason, meta, extensions: {}, }
}

///|
pub fn CreateMessageResult::text(
  model : String,
  content : String,
  stop_reason? : String,
) -> Self {
  CreateMessageResult::new(
    Role::Assistant,
    model,
    SamplingContent::text(content),
    stop_reason?,
  )
}

///|
pub fn CreateMessageResult::from_json(v : Json) -> Self raise Err {
  let (f, m) = (w_obj(v), SamplingMessage::from_json(v))
  let (role, content, meta) = (m.role, m.content, m.meta)
  let (model, stop_reason) = (w_str(f, "model"), w_ostr(f, "stopReason"))
  let extensions = w_ext(f, ["role", "model", "content", "stopReason", "_meta"])
  { role, model, content, stop_reason, meta, extensions, }
}

///|
pub fn CreateMessageResult::to_json(s : Self) -> Json {
  let f = w_ext(s.extensions, [
    "role", "model", "content", "stopReason", "_meta",
  ])
  p2(f, "role", Json(s.role), "model", js(s.model))
  f.set("content", Json(s.content))
  ignore((w_pstr(f, "stopReason", s.stop_reason), w_pmeta(f, s.meta)))
  jo(f)
}
