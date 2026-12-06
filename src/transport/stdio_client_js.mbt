///|
type SCT = StdioClientTransport

///|
#external
priv type JsChildProcess

///|
#external
priv type JsStdinWriter

///|
priv struct ChildExit {
  code : Int32
}

///|
priv struct StartedChild {
  child : JsChildProcess
  exit : @js_async.Promise[ChildExit]
  stdout : @js_async.JsReadableStream
  writer : JsStdinWriter
}

///|
extern "js" fn js_start_child_ffi(
  cmd : String,
  args : FixedArray[String],
  keys : FixedArray[String],
  vals : FixedArray[String],
) -> @js_async.Promise[StartedChild] =
  #| async (cmd, args, keys, vals) => {
  #|   const { spawn } = await import('node:child_process')
  #|   const { Readable, Writable } = await import('node:stream')
  #|   const env = { ...globalThis.process.env }
  #|   for (let i = 0; i < keys.length; i++) env[keys[i]] = vals[i]
  #|   return new Promise((resolve, reject) => {
  #|     const child = spawn(cmd, args, { stdio: ['pipe', 'pipe', 'inherit'], env })
  #|     const exit = new Promise((res) => child.once('exit', (code) => res({ code: code === null ? -1 : code })))
  #|     child.once('spawn', () => {
  #|       child.on('error', () => {})
  #|       try {
  #|         resolve({ child, exit, stdout: Readable.toWeb(child.stdout), writer: Writable.toWeb(child.stdin).getWriter() })
  #|       } catch (e) { try { child.kill() } catch {} reject(e) }
  #|     })
  #|     child.once('error', (err) => reject(err))
  #|   })
  #| }

///|
extern "js" fn writer_write(
  w : JsStdinWriter,
  d : String,
) -> @js_async.Promise[Unit] =
  #| (w, s) => w.write(s)

///|
extern "js" fn graceful_close(
  writer : JsStdinWriter,
  child : JsChildProcess,
  exit : @js_async.Promise[ChildExit],
) -> Unit =
  #| (writer, child, exit) => {
  #|   const t = setTimeout(() => { try { child.kill() } catch {} }, 5000)
  #|   exit.then(() => clearTimeout(t)).catch(() => clearTimeout(t))
  #|   try { writer.close().catch(() => {}) } catch {}
  #| }

///|
pub struct StdioClientTransport {
  cmd : String
  args : Array[String]
  extra_env : Map[String, String]
  mut closed : Bool
  send_mutex : @async.Mutex
  priv mut reader : &@io.TextReader?
  priv mut stop_reader : () -> Unit
  priv mut child : JsChildProcess?
  priv mut writer : JsStdinWriter?
  priv mut exit : @js_async.Promise[ChildExit]?
}

///|
pub fn SCT::StdioClientTransport(
  cmd~ : String,
  args~ : Array[String] = [],
  extra_env~ : Map[String, String] = {},
) -> SCT {
  let closed = false
  let send_mutex = @async.Mutex::Mutex()
  let reader = None
  let stop_reader = () => ()
  let (child, writer, exit) = (None, None, None)
  {
    cmd,
    args,
    extra_env,
    closed,
    send_mutex,
    reader,
    stop_reader,
    child,
    writer,
    exit,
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
  let started = js_start_child_ffi(
    s.cmd,
    FixedArray::from_array(s.args),
    FixedArray::from_array(s.extra_env.keys().to_array()),
    FixedArray::from_array(s.extra_env.values().to_array()),
  ).wait() catch {
    e =>
      raise @types.WriteError(
        "Failed to spawn process '\{s.cmd}': " + e.to_string(),
      )
  }
  let rs = @js_async.ReadableStream::from_js(started.stdout)
  s.reader = Some(@io.Utf8Reader::Utf8Reader(rs))
  s.stop_reader = () => rs.close()
  s.child = Some(started.child)
  s.writer = Some(started.writer)
  s.exit = Some(started.exit)
  group.spawn_bg(no_wait=true, () => {
    let ctrl = @js_async.AbortController()
    if @async.handle_cancellation(() => started.exit.wait(abort_controller=ctrl))
      is None {
      graceful_close(started.writer, started.child, started.exit)
      ignore(started.exit.wait()) catch {
        _ => ()
      }
    }
  })
}

///|
pub async fn SCT::receive(s : Self) -> String? {
  let _ = if s.closed { return None }
  guard s.reader is Some(r) else {
    raise @types.InvalidState("Transport not started — call start() first")
  }
  let line = r.read_until("\n") catch {
    e => raise transport_read_error(e, "Failed to read from child process: ")
  }
  match line {
    None => {
      s.closed = true
      None
    }
    Some(l) => {
      let m = l.trim().to_owned()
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
  writer_write(w, line + "\n").wait() catch {
    e => raise transport_write_error(e, "Failed to write to child stdin: ")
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
  s.closed = true
  let _ = if (s.writer, s.child, s.exit) is (Some(w), Some(c), Some(ex)) {
    graceful_close(w, c, ex)
  }
  s.writer = None
  s.child = None
  s.exit = None
  (s.stop_reader)()
  s.reader = None
}
