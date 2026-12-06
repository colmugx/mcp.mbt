///|
priv struct ResourceEntry {
  definition : ResourceDefinition
  handler : ResH
}

///|
struct ResourceRegistry {
  resources : Map[String, ResourceEntry]
  templates : Map[String, ResourceTemplateDefinition]
}

///|
fn ResourceRegistry::ResourceRegistry() -> ResourceRegistry {
  { resources: Map([]), templates: Map([]), }
}

///|
fn ResourceRegistry::register(
  s : Self,
  uri : String,
  name : String,
  description : String,
  mime_type : String,
  h : ResH,
) -> Unit {
  s.register_definition(
    ResourceDefinition::new(uri, name, description~, mime_type~),
    h,
  )
}

///|
fn ResourceRegistry::register_definition(
  s : Self,
  d : ResourceDefinition,
  h : ResH,
) -> Unit {
  s.resources[d.uri] = { definition: d, handler: h, }
}

///|
fn ResourceRegistry::register_simple(
  s : Self,
  uri : String,
  name : String,
  description : String,
  mime_type : String,
  h : SimpleResH,
) -> Unit {
  s.register(uri, name, description, mime_type, (c, _) => {
    h(c).map(r => @resource.ResourceReadOutcome::Complete(r))
  })
}

///|
fn ResourceRegistry::list_resources(s : Self) -> Array[ResourceDefinition] {
  let es = Array::from_iter(s.resources.values())
  es.sort_by((a, b) => a.definition.uri.compare(b.definition.uri))
  es.map(e => e.definition)
}

///|
fn ResourceRegistry::list_templates(
  s : Self,
) -> Array[ResourceTemplateDefinition] {
  let es = Array::from_iter(s.templates.values())
  es.sort_by((a, b) => a.uri_template.compare(b.uri_template))
  es
}
