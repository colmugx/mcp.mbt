///|
pub(all) struct NotificationHandlers {
  on_tools_changed : (() -> Unit)?
  on_resources_changed : (() -> Unit)?
  on_prompts_changed : (() -> Unit)?
  on_progress : ((ProgressNotification) -> Unit)?
  on_cancelled : ((CancelledNotification) -> Unit)?
  on_resource_updated : ((ResourceUpdatedNotification) -> Unit)?
  on_message : ((String, Json?) -> Unit)?
}

///|
pub fn NotificationHandlers::empty() -> Self {
  let (on_tools_changed, on_resources_changed) = (None, None)
  let (on_prompts_changed, on_progress, on_cancelled) = (None, None, None)
  {
    on_tools_changed,
    on_resources_changed,
    on_prompts_changed,
    on_progress,
    on_cancelled,
    on_resource_updated: None,
    on_message: None,
  }
}

///|
fn handle_server_notification(
  h : NotificationHandlers,
  n : Notification,
) -> Unit {
  match n.method_name {
    "notifications/tools/list_changed" =>
      ignore(if h.on_tools_changed is Some(f) { f() })
    "notifications/resources/list_changed" =>
      ignore(if h.on_resources_changed is Some(f) { f() })
    "notifications/prompts/list_changed" =>
      ignore(if h.on_prompts_changed is Some(f) { f() })
    "notifications/progress" =>
      ignore(
        if h.on_progress is Some(f) &&
          n.params is Some(Object(o)) &&
          parse_progress_notification(o) is Some(pn) {
          f(pn)
        },
      )
    "notifications/cancelled" =>
      ignore(
        if h.on_cancelled is Some(f) &&
          n.params is Some(Object(o)) &&
          parse_cancelled_notification(o) is Some(cn) {
          f(cn)
        },
      )
    "notifications/resources/updated" =>
      ignore(
        if h.on_resource_updated is Some(f) &&
          n.params is Some({ "uri": String(uri), .. }) {
          f({ uri, })
        },
      )
    _ => ignore(if h.on_message is Some(f) { f(n.method_name, n.params) })
  }
}

///|
fn parse_progress_notification(o : MapJ) -> ProgressNotification? {
  Some(ProgressNotification::from_json(Json::object(o))) catch {
    _ => None
  }
}

///|
fn parse_cancelled_notification(o : MapJ) -> CancelledNotification? {
  guard o.get("requestId") is Some(v) else { return None }
  let request_id = RId::from_json(v) catch { _ => return None }
  let reason = if o.get("reason") is Some(String(r)) { Some(r) } else { None }
  Some({ request_id, reason, })
}
