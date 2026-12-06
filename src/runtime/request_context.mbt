///|
type MapJ = Map[String, Json]

///|
#derive(Eq, Debug)
pub(all) struct Principal {
  id : String
  scopes : Array[String]
  attributes : MapJ
}

///|
pub fn Principal::new(
  id : String,
  scopes~ : Array[String] = [],
  attributes~ : MapJ = {},
) -> Self {
  { id, scopes, attributes, }
}

///|
pub struct CancellationToken {
  mut cancelled : Bool
  callbacks : Map[Int32, () -> Unit]
  mut next_callback_id : Int32
}

///|
pub fn CancellationToken::new() -> Self {
  { cancelled: false, callbacks: {}, next_callback_id: 0, }
}

///|
pub fn CancellationToken::is_cancelled(s : Self) -> Bool {
  s.cancelled
}

///|
pub fn CancellationToken::on_cancel(
  s : Self,
  cb : () -> Unit,
) -> CancellationRegistration {
  let id = s.next_callback_id
  s.next_callback_id += 1
  let _ = if s.cancelled { cb() } else { s.callbacks[id] = cb }
  { token: s, id, }
}

///|
pub struct CancellationRegistration {
  token : CancellationToken
  id : Int32
}

///|
pub fn CancellationRegistration::dispose(s : Self) -> Unit {
  s.token.callbacks.remove(s.id)
}

///|
pub fn CancellationToken::cancel(s : Self) -> Unit {
  if !s.cancelled {
    s.cancelled = true
    let cbs = s.callbacks.values().to_array()
    s.callbacks.clear()
    for cb in cbs {
      cb()
    }
  }
}

///|
#derive(Debug)
pub(all) suberror RequestCancelled {
  RequestCancelled
}

///|
pub fn CancellationToken::throw_if_cancelled(
  s : Self,
) -> Unit raise RequestCancelled {
  let _ = if s.cancelled { raise RequestCancelled }
}

///|
pub struct ProgressReporter {
  send : async (Double, Double?, String?) -> Unit
  cancellation_token : CancellationToken
}

///|
pub fn ProgressReporter::new(
  send : async (Double, Double?, String?) -> Unit,
  cancellation_token~ : CancellationToken = CancellationToken::new(),
) -> Self {
  { send, cancellation_token, }
}

///|
pub async fn ProgressReporter::report(
  s : Self,
  progress : Double,
  total? : Double,
  message? : String,
) -> Unit {
  s.cancellation_token.throw_if_cancelled()
  (s.send)(progress, total, message)
}

///|
pub(all) struct RequestContext {
  request_id : @types.RequestId
  meta : MapJ
  principal : Principal?
  input_responses : MapJ
  continuation_state : Json?
  cancellation_token : CancellationToken
  progress_reporter : ProgressReporter
}

///|
pub fn RequestContext::new(
  request_id : @types.RequestId,
  meta~ : MapJ = {},
  principal? : Principal,
  input_responses~ : MapJ = {},
  continuation_state? : Json,
  cancellation_token~ : CancellationToken = CancellationToken::new(),
  progress_reporter? : ProgressReporter,
) -> Self {
  let (meta, input_responses) = (meta.copy(), input_responses.copy())
  let progress_reporter = progress_reporter.unwrap_or_else(() => {
    ProgressReporter::new((_, _, _) => (), cancellation_token~)
  })
  {
    request_id,
    meta,
    principal,
    input_responses,
    continuation_state,
    cancellation_token,
    progress_reporter,
  }
}
