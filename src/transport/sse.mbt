///|
pub struct SseEventReader {
  buf : @lexbuf.AsyncLexbuf
  decode_failed : Ref[Bool]
}

///|
pub fn SseEventReader::new(client : @http.ClientConnection) -> SseEventReader {
  sse_reader_from_bytes(() => client.read())
}

///|
fn sse_reader_from_bytes(refill : async () -> Bytes?) -> SseEventReader {
  let (decode_failed, tail, first) = (Ref(false), Ref(b""), Ref(true))
  let buf = @lexbuf.AsyncLexbuf::from_fn(() => {
    while true {
      guard refill() is Some(chunk) else {
        let _ = if !tail.val.is_empty() { decode_failed.val = true }
        return None
      }
      let bs = if tail.val.is_empty() { chunk } else { tail.val + chunk }
      let end = if bs.is_empty() {
        0
      } else {
        let mut s = bs.length() - 1
        while s > 0 && bs[s] >= 0x80 && bs[s] <= 0xbf {
          s -= 1
        }
        let sz = match bs[s] {
          0xc2..<=0xdf => 2
          0xe0..<=0xef => 3
          0xf0..<=0xf4 => 4
          _ => 1
        }
        if bs.length() - s < sz {
          s
        } else {
          bs.length()
        }
      }
      tail.val = if end == bs.length() { b"" } else { bs[end:].to_owned() }
      let _ = if end == 0 { continue }
      let dec = @utf8.decode(bs[:end], ignore_bom=first.val) catch {
        _ => {
          decode_failed.val = true
          return None
        }
      }
      first.val = false
      let _ = if !dec.is_empty() { return Some(dec) }
    }
    None
  })
  { buf, decode_failed, }
}

///|
pub async fn SseEventReader::next(s : Self) -> (String?, String?) {
  let sc = scan_sse_event(s.buf, [], None) catch {
    e => raise transport_read_error(e, "Failed to read SSE response: ")
  }
  if s.decode_failed.val {
    s.decode_failed.val = false
    raise @types.ReadError("SSE body is not valid UTF-8")
  }
  sc
}

///|
pub async fn read_sse_event(
  client : @http.ClientConnection,
) -> (String?, String?) {
  SseEventReader::new(client).next()
}

///|
#derive(Eq, @debug.Debug)
pub enum SseEventVerdict {
  Message(String)
  Skip
  Eof
}

///|
pub fn sse_event_verdict(data : String?, id : String?) -> SseEventVerdict {
  match data {
    Some(ej) => if ej.trim().length() > 0 { Message(ej) } else { Skip }
    None => if id is Some(_) { Skip } else { Eof }
  }
}

///|
async fn scan_sse_event(
  buf : @lexbuf.AsyncLexbuf,
  data : Array[StringView],
  event_id : String?,
) -> (String?, String?) {
  let join_d = () => if data.is_empty() { None } else { Some(data.join("\n")) }
  let sp = (v : StringView) => if v is [' ', .. r] { r } else { v }
  lexscan buf {
    re"^data:" + (re"[^\n\r]*" as v) + re"(\r\n|\r|\n)?" => {
      data.push(sp(v))
      scan_sse_event(buf, data, event_id)
    }
    re"^id:" + (re"[^\n\r]*" as v) + re"(\r\n|\r|\n)?" =>
      scan_sse_event(buf, data, Some(sp(v).to_owned()))
    re"^(\r\n|\r|\n)" =>
      if data.is_empty() && event_id is None {
        scan_sse_event(buf, [], None)
      } else {
        (join_d(), event_id)
      }
    re"^:[^\n\r]*(\r\n|\r|\n)?" | re"^[^\n\r]+(\r\n|\r|\n)?" =>
      scan_sse_event(buf, data, event_id)
    _ => (join_d(), event_id)
  }
}
