///|
type SCT = StdioClientTransport

///|
pub struct StdioClientTransport {
  cmd : String
  args : Array[String]
  extra_env : Map[String, String]
  mut closed : Bool
  mut reader : @process.ReadFromProcess?
  mut raw_writer : @process.WriteToProcess?
  mut writer : @io.BufferedWriter[@process.WriteToProcess]?
  send_mutex : @async.Mutex
}

///|
pub fn SCT::StdioClientTransport(
  cmd~ : String,
  args~ : Array[String] = [],
  extra_env~ : Map[String, String] = {},
) -> SCT {
  let (closed, reader, raw_writer, writer) = (false, None, None, None)
  {
    cmd,
    args,
    extra_env,
    closed,
    reader,
    raw_writer,
    writer,
    send_mutex: @async.Mutex::Mutex(),
  }
}

///|
pub async fn SCT::start(s : Self, group : @async.TaskGroup) -> Unit raise TErr {
  let _ = if s.closed {
    raise @types.InvalidState("Cannot start a closed transport")
  }
  let _ = if s.reader is Some(_) {
    raise @types.InvalidState("Transport already started")
  }
  let (in_inp, in_w) = @process.write_to_process() catch {
    e => raise @types.WriteError("Failed to create stdin pipe: \{e}")
  }
  errdefer in_w.close()
  let (out_r, out_out) = @process.read_from_process() catch {
    e => raise @types.ReadError("Failed to create stdout pipe: \{e}")
  }
  errdefer out_r.close()
  ignore(
    @process.spawn(
      group,
      s.cmd,
      s.args,
      extra_env=s.extra_env,
      stdin=@process.ProcessInput::Shared(in_inp),
      stdout=@process.ProcessOutput::Shared(out_out),
      cancel_handler=@process.graceful_cancel(timeout=5000),
      no_wait=true,
    ) catch {
      e => raise @types.WriteError("Failed to spawn process '\{s.cmd}': \{e}")
    },
  )
  s.reader = Some(out_r)
  s.raw_writer = Some(in_w)
  s.writer = Some(@io.BufferedWriter::BufferedWriter(in_w, size=8192))
}

///|
pub async fn SCT::receive(s : Self) -> String? {
  let _ = if s.closed { return None }
  guard s.reader is Some(r) else {
    raise @types.InvalidState("Transport not started — call start() first")
  }
  let line = r.text.read_until("\n") catch {
    e => raise transport_read_error(e, "Failed to read from child process: ")
  }
  match line {
    None => {
      s.closed = true
      None
    }
    Some(lv) => {
      let m = lv.trim().to_owned()
      if m.is_empty() {
        s.receive()
      } else {
        Some(m)
      }
    }
  }
}

///|
pub async fn SCT::send(s : Self, message : String) -> Unit {
  let p = @validation.parse_json(message) catch {
    _ => raise @types.WriteError("Invalid JSON-RPC message: Invalid JSON")
  }
  s.send_impl(message, p)
}

///|
pub async fn SCT::send_json(s : Self, parsed : Json) -> Unit {
  validate_jsonrpc_value(parsed)
  s.send_impl(parsed.stringify(), parsed)
}

///|
async fn SCT::write_raw(s : Self, line : String) -> Unit {
  let _ = if s.closed {
    raise @types.InvalidState("Cannot send on closed transport")
  }
  guard s.writer is Some(w) else {
    raise @types.InvalidState("Transport not started — call start() first")
  }
  errdefer s.close()
  w.write(@utf8.encode(line + "\n")) catch {
    e =>
      raise transport_write_error(
        e, "Failed to write JSON-RPC line to child stdin: ",
      )
  }
  w.flush() catch {
    e => raise transport_write_error(e, "Failed to flush child stdin: ")
  }
}

///|
async fn SCT::send_impl(s : Self, message : String, parsed : Json) -> Unit {
  s.send_mutex.acquire()
  defer s.send_mutex.release()
  let _ = if s.closed {
    raise @types.InvalidState("Cannot send on closed transport")
  }
  guard s.writer is Some(_) else {
    raise @types.InvalidState("Transport not started — call start() first")
  }
  validate_jsonrpc_value(parsed) catch {
    e => raise @types.WriteError("Invalid JSON-RPC message: " + e.message())
  }
  s.write_raw(message)
}

///|
pub async fn SCT::send_notification(s : Self, n : Notif) -> Unit {
  s.send_mutex.acquire()
  defer s.send_mutex.release()
  s.write_raw(n.to_jsonrpc_string())
}

///|
pub fn SCT::close(s : Self) -> Unit {
  let _ = if s.closed { return }
  let _ = if s.raw_writer is Some(w) { w.close() }
  let _ = if s.reader is Some(r) { r.close() }
  s.writer = None
  s.raw_writer = None
  s.reader = None
  s.closed = true
}
