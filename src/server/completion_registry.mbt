///|
pub struct CompletionRegistry {
  handlers : Map[String, CompH]
}

///|
pub fn CompletionRegistry::new() -> CompletionRegistry {
  { handlers: Map([]), }
}

///|
fn comp_key(r : CompletionReference) -> String {
  match r {
    Prompt(name~, ..) => "prompt:" + name
    Resource(uri~, ..) => "resource:" + uri
  }
}

///|
pub fn CompletionRegistry::register(
  s : Self,
  reference : CompletionReference,
  handler : CompH,
) -> Self {
  s.handlers[comp_key(reference)] = handler
  s
}

///|
async fn handle_completion(server : S, ctx : Ctx, params : Json) -> String {
  let id = ctx.request_id
  guard server.completion_registry is Some(reg) else {
    return jsonrpc_error_str(id, -32601, "Completion capability is not enabled")
  }
  let p = CompleteRequestParams::from_json(params) catch {
    e => return jsonrpc_error_from(id, e)
  }
  let out = match reg.handlers.get(comp_key(p.reference)) {
    Some(h) => h(ctx, p)
    None => Ok(CompletionResult::new([]))
  }
  ctx.cancellation_token.throw_if_cancelled()
  match out {
    Ok(r) => {
      let rj = r.to_json()
      ignore(CompletionResult::from_json(rj)) catch {
        _ =>
          return jsonrpc_error_str(
            id, -32603, "Handler returned an invalid completion result",
          )
      }
      jsonrpc_success_str(server, id, rj)
    }
    Err(e) => jsonrpc_error_from(id, e)
  }
}

///|
pub fn S::with_completions(s : Self, registry : CompletionRegistry) -> Self {
  { ..s, completion_registry: Some(registry), }
}
