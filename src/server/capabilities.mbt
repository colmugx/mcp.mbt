///|
fn S::tools_are_enabled(s : Self) -> Bool {
  s.tools_enabled.unwrap_or(!s.registry.tools.is_empty())
}

///|
fn S::resources_are_enabled(s : Self) -> Bool {
  s.resources_enabled.unwrap_or(
    !s.resource_registry.resources.is_empty() ||
    !s.resource_registry.templates.is_empty(),
  )
}

///|
fn S::prompts_are_enabled(s : Self) -> Bool {
  s.prompts_enabled.unwrap_or(!s.prompt_registry.prompts.is_empty())
}

///|
fn S::supported_subscription_filter(
  s : Self,
  req : SubscriptionFilter,
) -> SubscriptionFilter {
  let tools_list_changed = req.tools_list_changed && s.tools_are_enabled()
  let resources_list_changed = req.resources_list_changed &&
    s.resources_are_enabled()
  let prompts_list_changed = req.prompts_list_changed && s.prompts_are_enabled()
  let resource_subscriptions = if s.resources_are_enabled() {
    req.resource_subscriptions.copy()
  } else {
    []
  }
  {
    tools_list_changed,
    resources_list_changed,
    prompts_list_changed,
    resource_subscriptions,
  }
}

///|
pub fn S::with_tools(s : Self, enabled~ : Bool = true) -> Self {
  { ..s, tools_enabled: Some(enabled), }
}

///|
pub fn S::with_resources(s : Self, enabled~ : Bool = true) -> Self {
  { ..s, resources_enabled: Some(enabled), }
}

///|
pub fn S::with_prompts(s : Self, enabled~ : Bool = true) -> Self {
  { ..s, prompts_enabled: Some(enabled), }
}

///|
pub fn S::capabilities(s : Self) -> ServerCapabilities {
  let extensions = if s.skills_are_enabled() {
    Some(
      Map::from_array([
        ("io.modelcontextprotocol/skills", ({ "directoryRead": true } : Json)),
      ]),
    )
  } else {
    None
  }
  let tools = if s.tools_are_enabled() {
    Some(ToolCapabilities::new(list_changed=true))
  } else {
    None
  }
  let resources = if s.resources_are_enabled() {
    Some(ResourceCapabilities::new(subscribe=true, list_changed=true))
  } else {
    None
  }
  let prompts = if s.prompts_are_enabled() {
    Some(PromptCapabilities::new(list_changed=true))
  } else {
    None
  }
  let completions : MapJ? = if s.completion_registry is Some(_) {
    Some(Map([]))
  } else {
    None
  }
  ServerCapabilities::new(
    extensions?,
    tools?,
    resources?,
    prompts?,
    completions?,
  )
}
