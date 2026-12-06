///|
type ST = StdioTransport

///|
pub struct StdioTransport {
  mut closed : Bool
  reader : @stdio.Input
  writer : @io.BufferedWriter[@stdio.Output]
}

///|
pub fn ST::StdioTransport() -> ST {
  {
    closed: false,
    reader: @stdio.stdin,
    writer: @io.BufferedWriter::BufferedWriter(@stdio.stdout, size=8192),
  }
}

///|
pub async fn ST::receive(s : Self) -> String? raise TErr {
  let _ = if s.closed { return None }
  let line = s.reader.text.read_until("\n") catch {
    e => raise @types.ReadError("Failed to read from stdin: \{Repr(e)}")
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
async fn ST::write_line(s : Self, line : String) -> Unit raise TErr {
  s.writer.write(@utf8.encode(line + "\n")) catch {
    e => raise @types.WriteError("Failed to write to stdout: \{Repr(e)}")
  }
  s.writer.flush() catch {
    e => raise @types.WriteError("Failed to flush stdout: " + e.to_string())
  }
}

///|
pub async fn ST::send(s : Self, message : String) -> Unit raise TErr {
  let _ = if s.closed {
    raise @types.InvalidState("Cannot send on closed transport")
  }
  validate_jsonrpc_message(message) catch {
    e => raise @types.WriteError("Invalid JSON-RPC message: " + e.message())
  }
  s.write_line(message)
}

///|
pub async fn ST::send_notification(s : Self, n : Notif) -> Unit raise TErr {
  let _ = if s.closed {
    raise @types.InvalidState("Cannot send on closed transport")
  }
  s.write_line(n.to_jsonrpc_string())
}

///|
pub fn ST::close(s : Self) -> Unit {
  s.closed = true
}
