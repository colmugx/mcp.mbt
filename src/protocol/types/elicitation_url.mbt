///|
fn url_hex(c : Char) -> Bool {
  c is ('0'..<='9' | 'a'..<='f' | 'A'..<='F')
}

///|
fn url_uint(s : String, max : Int32) -> Bool {
  let _ = if s.is_empty() { return false }
  for c in s; v = 0 {
    let _ = if !(c is ('0'..<='9')) { return false }
    let v = v * 10 + c.to_int() - 48
    let _ = if v > max { return false }
    continue v
  } nobreak {
    true
  }
}

///|
fn url_ipv6(host : String) -> Bool {
  let halves = host.split("::").to_array()
  let _ = if halves.length() > 2 { return false }
  let mut groups = 0
  let mut ipv4 = false
  for half in halves {
    let _ = if half.is_empty() { continue }
    for g in half.split(":") {
      let _ = if ipv4 { return false }
      if g.contains(".") {
        ipv4 = true
        let octs = g.split(".").to_array()
        let _ = if !host.has_suffix(g) || octs.length() != 4 { return false }
        for o in octs {
          if o.is_empty() ||
            o.length() > 3 ||
            (o.length() > 1 && o.has_prefix("0")) ||
            !url_uint(o.to_owned(), 255) {
            return false
          }
        }
        groups += 2
      } else {
        if g.is_empty() || g.length() > 4 || !g.iter().all(url_hex) {
          return false
        }
        groups += 1
      }
    }
  }
  if halves.length() == 2 {
    groups < 8
  } else {
    groups == 8
  }
}

///|
fn valid_elicitation_url(url : String) -> Bool {
  for c in url; esc = 0 {
    if c <= ' ' ||
      c == '\u{7f}' ||
      c is ('\\' | '<' | '>' | '"' | '{' | '}' | '|' | '^' | '`') {
      return false
    }
    if esc > 0 {
      let _ = if !url_hex(c) { return false }
      continue esc - 1
    }
    continue if c == '%' { 2 } else { 0 }
  } nobreak {
    let _ = if esc != 0 { return false }
  }
  guard url.split_once(":") is Some((sc, rest)) &&
    !sc.is_empty() &&
    !rest.is_empty() else {
    return false
  }
  for i, c in sc {
    let ok = if i == 0 {
      c is ('a'..<='z' | 'A'..<='Z')
    } else {
      c is ('a'..<='z' | 'A'..<='Z' | '0'..<='9' | '+' | '-' | '.')
    }
    let _ = if !ok { return false }
  }
  let low = sc.to_lower().to_owned()
  if !rest.has_prefix("//") {
    return !["http", "https", "ws", "wss", "ftp"].contains(low)
  }
  let auth = StringBuilder()
  for c in rest[2:] {
    let _ = if c is ('/' | '?' | '#') { break }
    auth.write_char(c)
  }
  let auth_s = auth.to_string()
  let hp = match auth_s.split_once("@") {
    Some((_, h)) => h
    None => auth_s
  }
  let _ = if hp.contains("@") { return false }
  let _ = if hp.is_empty() { return low == "file" }
  if hp.has_prefix("[") {
    guard hp.split_once("]") is Some((h, tail)) && url_ipv6(h[1:].to_owned()) else {
      return false
    }
    return tail.is_empty() ||
      (
        tail.has_prefix(":") &&
        (tail.length() == 1 || url_uint(tail[1:].to_owned(), 65535))
      )
  }
  let host = match hp.split_once(":") {
    Some((h, p)) => {
      if !p.is_empty() && !url_uint(p.to_owned(), 65535) {
        return false
      }
      h
    }
    None => hp
  }
  !host.is_empty() && !host.contains("[") && !host.contains("]")
}
