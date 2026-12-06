///|
fn scoped_request_key(scope : String, id : String) -> String {
  return if scope == "" { id } else { scope + ":" + id }
}

///|
fn S::new_request_scope(s : Self) -> String {
  s.next_scope_id += 1
  "transport:" + (s.next_scope_id - 1).to_string()
}

///|
fn S::cancel_scope(s : Self, scope : String) -> Unit {
  let pfx = scope + ":"
  for kv in s.active_requests.to_array() {
    let _ = if kv.0.has_prefix(pfx) { kv.1.cancel() }
  }
  for kv in s.subscriptions.to_array() {
    if kv.0.has_prefix(pfx) {
      kv.1.cancellation_registration.dispose()
      s.subscriptions.remove(kv.0)
      kv.1.cancellation_token.cancel()
    }
  }
}

///|
async fn S::dispatch_runtime_request(
  s : Self,
  req : JsonRpcRequest,
  reply : QStr,
  group : @async.TaskGroup,
  scope : String,
  principal : Principal?,
  token : Tok,
) -> Unit {
  if is_fast_method(req.method_name) {
    let _ = if token.is_cancelled() { return }
    let resp = s.handle_parsed_request(
      req,
      principal?,
      cancellation_token=token,
    ) catch {
      _ =>
        if token.is_cancelled() || @async.is_being_cancelled() {
          return
        } else {
          jsonrpc_error_str(req.id, -32603, "Internal server error")
        }
    }
    let _ = if !token.is_cancelled() { reply.put(resp) catch { _ => () } }
    return
  }
  let key = scoped_request_key(scope, req.id.key())
  if s.active_requests.contains(key) || s.subscriptions.contains(key) {
    return reply.put(
      jsonrpc_error_str(req.id, -32600, "Duplicate active request id"),
    )
  }
  s.active_requests[key] = token
  let (done, reg) : (Ref[Bool], Ref[@runtime.CancellationRegistration?]) = (
    Ref(false),
    Ref(None),
  )
  let task = group.spawn(
    () => {
      defer {
        done.val = true
        let _ = if reg.val is Some(r) { r.dispose() }
        s.active_requests.remove(key)
      }
      let _ = if token.is_cancelled() { return }
      let rep = ProgressReporter::new(
        (prog, tot, msg) => {
          token.throw_if_cancelled()
          if req.params is { "_meta": { "progressToken": pt, .. }, .. } {
            let f : MapJ = {
              "progressToken": pt,
              "progress": Json::number(prog),
            }
            let _ = if tot is Some(t) { f["total"] = Json::number(t) }
            let _ = if msg is Some(m) { f["message"] = Json::string(m) }
            reply.put(
              Json::object({
                "jsonrpc": "2.0",
                "method": "notifications/progress",
                "params": Json::object(f),
              }).stringify(),
            )
          }
        },
        cancellation_token=token,
      )
      let resp = s.handle_parsed_request(
        req,
        principal?,
        cancellation_token=token,
        progress_reporter=rep,
      ) catch {
        _ =>
          if token.is_cancelled() || @async.is_being_cancelled() {
            return
          } else {
            jsonrpc_error_str(req.id, -32603, "Internal server error")
          }
      }
      let _ = if !token.is_cancelled() && !@async.is_being_cancelled() {
        reply.put(resp) catch {
          _ => ()
        }
      }
    },
    no_wait=true,
  )
  let _ = if !done.val { reg.val = Some(token.on_cancel(() => task.cancel())) }
}
