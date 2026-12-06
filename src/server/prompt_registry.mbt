///|
priv struct PromptEntry {
  definition : PromptDefinition
  handler : PromptH
}

///|
struct PromptRegistry {
  prompts : Map[String, PromptEntry]
}

///|
fn PromptRegistry::PromptRegistry() -> PromptRegistry {
  { prompts: Map([]), }
}

///|
fn PromptRegistry::register(
  s : Self,
  name : String,
  description : String,
  arguments : PArgs,
  handler : PromptH,
) -> Unit {
  s.register_definition(
    PromptDefinition::new(name, description~, arguments~),
    handler,
  )
}

///|
fn PromptRegistry::register_definition(
  s : Self,
  d : PromptDefinition,
  h : PromptH,
) -> Unit {
  s.prompts[d.name] = { definition: d, handler: h, }
}

///|
fn PromptRegistry::register_simple(
  s : Self,
  name : String,
  description : String,
  arguments : PArgs,
  h : SimplePromptH,
) -> Unit {
  s.register(name, description, arguments, (c, p) => {
    h(c, p).map(r => @prompt.PromptGetOutcome::Complete(r))
  })
}

///|
fn PromptRegistry::list_prompts(s : Self) -> Array[PromptDefinition] {
  let es = Array::from_iter(s.prompts.values())
  es.sort_by((a, b) => a.definition.name.compare(b.definition.name))
  es.map(e => e.definition)
}
