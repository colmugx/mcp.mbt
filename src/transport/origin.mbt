///|
pub fn origin_allowed(
  origin : String,
  allowed_origins : Array[String]?,
) -> Bool {
  match allowed_origins {
    Some(list) => list.contains(origin)
    None => {
      let auth = if origin is [.. "https://", .. r] {
        r.to_owned()
      } else if origin is [.. "http://", .. r] {
        r.to_owned()
      } else {
        return false
      }
      let host = StringBuilder()
      let mut br = false
      let mut port = false
      let mut pd = 0
      for c in auth {
        if port {
          let _ = if c is ('0'..<='9') { pd += 1 } else { return false }
        } else {
          match c {
            '/' | '?' | '#' => return false
            '[' =>
              if br {
                return false
              } else {
                br = true
                host.write_char('[')
              }
            ']' =>
              if br {
                br = false
                host.write_char(']')
              } else {
                return false
              }
            ':' => if br { host.write_char(':') } else { port = true }
            _ => host.write_char(c)
          }
        }
      }
      let l = host.to_string().to_lower()
      !br &&
      !(port && pd == 0) &&
      (l == "127.0.0.1" || l == "localhost" || l == "[::1]")
    }
  }
}
