///|
async fn MCPClient::pump_direct_responses(s : Self, group : TaskGroup) -> Unit {
  s.receive_mutex.acquire()
  defer s.receive_mutex.release()
  while !s.response_map.is_empty() && !s.event_loop_started {
    let msg = s.transport.receive_decoded() catch {
      e =>
        if @async.is_being_cancelled() {
          raise e
        } else {
          return s.close_pending_response_queues()
        }
    }
    match msg {
      Some((raw, parsed)) => s.route_received_message(raw, parsed, group)
      None => return s.close_pending_response_queues()
    }
  }
}

///|
fn MCPClient::close_pending_response_queues(s : Self) -> Unit {
  let qs = s.response_map.values().collect()
  s.response_map.clear()
  for q in qs {
    q.close(clear=true)
  }
}

///|
fn MCPClient::route_received_message(
  s : Self,
  raw : String,
  parsed : Json,
  group : TaskGroup,
) -> Unit {
  guard parsed is Object(o) else { return s.close_pending_response_queues() }
  if o.get("method") is Some(_) && o.get("id") is Some(id) {
    if s.legacy_mode {
      s.handle_server_request(o, group)
    } else {
      let r = jsonrpc_error_str(
        id, -32601, "method not found: server-initiated requests were removed in MCP 2026-07-28, use MRTR inputRequests",
      )
      group.spawn_bg(() => s.transport.send(r) catch { _ => () })
    }
  } else if o.get("method") is Some(String(method_name)) {
    let params = o.get("params")
    if extract_subscription_id(params) is Some(sid) &&
      s.subscription_handlers.get(sid) is Some(h) {
      h(params.unwrap_or(Json::null()))
    } else {
      handle_server_notification(s.notification_handlers, {
        method_name,
        params,
      })
    }
  } else if o.get("id") is Some(_) {
    s.dispatch_response(raw, o, parsed)
  }
}
