///|
#derive(Eq, Debug)
pub(all) struct Notification {
  method_name : String
  params : Json?
}

///|
pub fn tools_list_changed_notification() -> Notification {
  { method_name: "notifications/tools/list_changed", params: None, }
}

///|
pub fn resources_list_changed_notification() -> Notification {
  { method_name: "notifications/resources/list_changed", params: None, }
}

///|
pub fn prompts_list_changed_notification() -> Notification {
  { method_name: "notifications/prompts/list_changed", params: None, }
}

///|
pub fn resources_updated_notification(uri : String) -> Notification {
  {
    method_name: "notifications/resources/updated",
    params: Some({ "uri": uri }),
  }
}

///|
pub fn progress_notification(
  token : ProgressToken,
  progress : Double,
  total? : Double,
  message? : String,
) -> Notification raise {
  let p : MapJ = {
    "progressToken": token.to_json(),
    "progress": JsonNumber::from_double(progress).to_json(),
  }
  w_pstr(p, "message", message)
  let _ = if total is Some(t) {
    p["total"] = JsonNumber::from_double(t).to_json()
  }
  { method_name: "notifications/progress", params: Some(jo(p)), }
}

///|
pub fn cancelled_notification(
  request_id : RequestId,
  reason? : String,
) -> Notification {
  let p : MapJ = { "requestId": request_id.to_json() }
  w_pstr(p, "reason", reason)
  { method_name: "notifications/cancelled", params: Some(jo(p)), }
}

///|
pub fn Notification::to_jsonrpc_string(s : Self) -> String {
  let o : Json = if s.params is Some(p) {
    { "jsonrpc": "2.0", "method": s.method_name, "params": p }
  } else {
    { "jsonrpc": "2.0", "method": s.method_name }
  }
  o.stringify()
}
