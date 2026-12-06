///|
fn era_jsonrpc_method(body : String) -> String {
  let json = @json.parse(body) catch { _ => return "" }
  if json is Object(obj) {
    match obj.get("method") {
      Some(String(m)) => m
      _ => ""
    }
  } else {
    ""
  }
}

///|
fn era_content_length(head : String) -> Int32 {
  let (lowered, marker) = (head.to_lower(), "content-length:")
  let start = match lowered.find(marker) {
    Some(s) => s
    None => return 0
  }
  let value = lowered[start + marker.length():].trim()
  let mut n = 0
  for c in value {
    if c >= '0' && c <= '9' {
      n = n * 10 + (c.to_int() - '0'.to_int())
    } else {
      break
    }
  }
  n
}

///|
fn era_http_response(
  status : String,
  content_type : String,
  body : String,
) -> String {
  "HTTP/1.1 " +
  status +
  "\r\nContent-Type: " +
  content_type +
  "\r\nContent-Length: " +
  body.length().to_string() +
  "\r\nConnection: close\r\n\r\n" +
  body
}

///|
fn era_hex_size(line : String) -> Int32 {
  let mut n = 0
  for c in line.trim() {
    let d = if c >= '0' && c <= '9' {
      c.to_int() - '0'.to_int()
    } else if c >= 'a' && c <= 'f' {
      c.to_int() - 'a'.to_int() + 10
    } else if c >= 'A' && c <= 'F' {
      c.to_int() - 'A'.to_int() + 10
    } else {
      return n
    }
    n = n * 16 + d
  }
  n
}

///|
async fn era_tcp_read_until(
  conn : @socket.Tcp,
  delimiter : BytesView,
) -> String? {
  match conn.read_until(delimiter) {
    Some(data) => Some(@utf8.decode(data))
    None => None
  }
}

///|
async fn era_read_chunked_body(conn : @socket.Tcp) -> String {
  let parts : Array[String] = []
  while true {
    let size_line = match era_tcp_read_until(conn, b"\r\n") {
      Some(l) => l
      None => break
    }
    let size = era_hex_size(size_line)
    let _ = if size == 0 { break }
    let data : Bytes? = Some(conn.read_exactly(size)) catch { _ => None }
    let data = match data {
      Some(d) => d
      None => break
    }
    let _ = conn.read_exactly(2) catch { _ => b"" } // chunk-terminating CRLF
    parts.push(@utf8.decode(data) catch { _ => "" })
  }
  parts.join("")
}

///|
async fn era_fake_handle_conn(
  conn : @socket.Tcp,
  legacy_only : Bool,
  methods : Array[String],
) -> Unit {
  let head = match era_tcp_read_until(conn, b"\r\n\r\n") {
    Some(h) => h
    None => return
  }
  let len = era_content_length(head)
  let body = if head.to_lower().contains("transfer-encoding: chunked") {
    era_read_chunked_body(conn)
  } else if len > 0 {
    @utf8.decode(conn.read_exactly(len)) catch {
      _ => ""
    }
  } else {
    ""
  }
  let rpc_method = era_jsonrpc_method(body)
  let _ = if rpc_method != "" { methods.push(rpc_method) }
  let response : String = match rpc_method {
    "initialize" =>
      era_http_response(
        "200 OK", "application/json", "{\"jsonrpc\":\"2.0\",\"id\":1,\"result\":{\"protocolVersion\":\"2025-11-25\",\"capabilities\":{},\"serverInfo\":{\"name\":\"era-fake\",\"version\":\"0.1\"}}}",
      )
    "server/discover" =>
      if legacy_only {
        era_http_response(
          "422 Unprocessable Entity", "text/plain", "Unexpected message, expect initialize request",
        )
      } else {
        era_http_response(
          "200 OK", "application/json", "{\"jsonrpc\":\"2.0\",\"id\":1,\"result\":{\"capabilities\":{\"tools\":{\"listChanged\":false}}}}",
        )
      }
    _ => era_http_response("202 Accepted", "application/json", "")
  }
  conn.write(@utf8.encode(response)) catch {
    _ => ()
  }
}

///|
async fn era_fake_server(
  server : @socket.TcpServer,
  legacy_only : Bool,
  methods : Array[String],
) -> Unit {
  while true {
    let conn = server.accept()
    era_fake_handle_conn(conn, legacy_only, methods)
    conn.close()
  }
}

///|
async test "e2e/http: era=Legacy connect_http sends initialize first, never discover" {
  let server = try! @socket.TcpServer::TcpServer(
    @socket.Addr::parse("127.0.0.1:47361"),
    reuse_addr=true,
  )
  defer server.close()
  let methods : Array[String] = []
  @async.with_task_group(group => {
    let server_task = group.spawn(async fn() {
      era_fake_server(server, true, methods)
    })
    try
      MCPClient::connect_http(
        url="http://127.0.0.1:47361/",
        name="era-test",
        version="0.1",
        era=Legacy,
      )
    catch {
      @types.MCPError::_ as e =>
        fail("era=Legacy connect failed: \{e.message()}")
      error => raise error
    } noraise {
      client => {
        assert_true(methods.length() > 0)
        @debug.assert_eq(methods[0], "initialize")
        assert_false(methods.contains("server/discover"))
        assert_true(client.backend is Legacy(_))
        client.close()
      }
    }
    server_task.cancel()
  })
}

///|
async test "e2e/http: era=Modern connect_http: legacy fallback forbidden, modern ok" {
  let legacy_server = try! @socket.TcpServer::TcpServer(
    @socket.Addr::parse("127.0.0.1:47362"),
    reuse_addr=true,
  )
  defer legacy_server.close()
  let legacy_methods : Array[String] = []
  @async.with_task_group(group => {
    let server_task = group.spawn(async fn() {
      era_fake_server(legacy_server, true, legacy_methods)
    })
    try
      MCPClient::connect_http(
        url="http://127.0.0.1:47362/",
        name="era-test",
        version="0.1",
        era=Modern,
      )
    catch {
      @types.MCPError::_ as e => {
        let msg = e.message()
        assert_true(msg.contains("era=Modern forbids legacy fallback"))
        assert_true(msg.contains("422"))
      }
      error => raise error
    } noraise {
      _ => fail("era=Modern unexpectedly connected to a legacy-only server")
    }
    server_task.cancel()
  })
  let modern_server = try! @socket.TcpServer::TcpServer(
    @socket.Addr::parse("127.0.0.1:47363"),
    reuse_addr=true,
  )
  defer modern_server.close()
  let modern_methods : Array[String] = []
  @async.with_task_group(group => {
    let server_task = group.spawn(async fn() {
      era_fake_server(modern_server, false, modern_methods)
    })
    try
      MCPClient::connect_http(
        url="http://127.0.0.1:47363/",
        name="era-test",
        version="0.1",
        era=Modern,
      )
    catch {
      @types.MCPError::_ as e =>
        fail("era=Modern connect to modern server failed: \{e.message()}")
      error => raise error
    } noraise {
      client => {
        @debug.assert_eq(modern_methods[0], "server/discover")
        assert_true(client.backend is Modern)
        client.close()
      }
    }
    server_task.cancel()
  })
}

///|
async test "e2e/http: era default matches Auto: probe modern, fall back on legacy" {
  let modern_server = try! @socket.TcpServer::TcpServer(
    @socket.Addr::parse("127.0.0.1:47364"),
    reuse_addr=true,
  )
  defer modern_server.close()
  let modern_methods : Array[String] = []
  @async.with_task_group(group => {
    let server_task = group.spawn(async fn() {
      era_fake_server(modern_server, false, modern_methods)
    })
    try
      MCPClient::connect_http(
        url="http://127.0.0.1:47364/",
        name="era-test",
        version="0.1",
      )
    catch {
      @types.MCPError::_ as e =>
        fail("default-era connect to modern server failed: \{e.message()}")
      error => raise error
    } noraise {
      client => {
        @debug.assert_eq(modern_methods[0], "server/discover")
        assert_true(client.backend is Modern)
        client.close()
      }
    }
    try
      MCPClient::connect_http(
        url="http://127.0.0.1:47364/",
        name="era-test",
        version="0.1",
        era=Auto,
      )
    catch {
      @types.MCPError::_ as e =>
        fail("era=Auto connect to modern server failed: \{e.message()}")
      error => raise error
    } noraise {
      client => {
        assert_true(client.backend is Modern)
        client.close()
      }
    }
    server_task.cancel()
  })
  let legacy_server = try! @socket.TcpServer::TcpServer(
    @socket.Addr::parse("127.0.0.1:47365"),
    reuse_addr=true,
  )
  defer legacy_server.close()
  let legacy_methods : Array[String] = []
  @async.with_task_group(group => {
    let server_task = group.spawn(async fn() {
      era_fake_server(legacy_server, true, legacy_methods)
    })
    try
      MCPClient::connect_http(
        url="http://127.0.0.1:47365/",
        name="era-test",
        version="0.1",
      )
    catch {
      @types.MCPError::_ as e =>
        fail("default-era connect to legacy server failed: \{e.message()}")
      error => raise error
    } noraise {
      client => {
        @debug.assert_eq(legacy_methods[0], "server/discover")
        @debug.assert_eq(legacy_methods[1], "initialize")
        assert_true(client.backend is Legacy(_))
        client.close()
      }
    }
    server_task.cancel()
  })
}

///|
async test "e2e/http: MCPHost::connect_http passes era through" {
  let server = try! @socket.TcpServer::TcpServer(
    @socket.Addr::parse("127.0.0.1:47366"),
    reuse_addr=true,
  )
  defer server.close()
  let methods : Array[String] = []
  @async.with_task_group(group => {
    let server_task = group.spawn(async fn() {
      era_fake_server(server, true, methods)
    })
    let host = MCPHost::MCPHost(name="host", version="0.1")
    try
      host.connect_http(
        name="legacy",
        url="http://127.0.0.1:47366/",
        era=Legacy,
      )
    catch {
      @types.MCPError::_ as e =>
        fail("host era=Legacy connect failed: \{e.message()}")
      error => raise error
    } noraise {
      _ => {
        assert_true(methods.length() > 0)
        @debug.assert_eq(methods[0], "initialize")
      }
    }
    try
      host.connect_http(
        name="modern",
        url="http://127.0.0.1:47366/",
        era=Modern,
      )
    catch {
      @types.MCPError::_ as e =>
        assert_true(e.message().contains("era=Modern forbids legacy fallback"))
      error => raise error
    } noraise {
      _ =>
        fail("host era=Modern unexpectedly connected to a legacy-only server")
    }
    host.close_all()
    server_task.cancel()
  })
}

///|
async fn era_gate_handle_conn(
  conn : @socket.Tcp,
  marker_seen : Array[Bool],
) -> Unit {
  let head = match era_tcp_read_until(conn, b"\r\n\r\n") {
    Some(h) => h
    None => return
  }
  let len = era_content_length(head)
  let body = if head.to_lower().contains("transfer-encoding: chunked") {
    era_read_chunked_body(conn)
  } else if len > 0 {
    @utf8.decode(conn.read_exactly(len)) catch {
      _ => ""
    }
  } else {
    ""
  }
  if head.to_lower().contains("x-r6-marker:") && head.contains("marker-value") {
    marker_seen.push(true)
  }
  let response : String = match era_jsonrpc_method(body) {
    "server/discover" =>
      era_http_response(
        "200 OK", "application/json", "{\"jsonrpc\":\"2.0\",\"id\":1,\"error\":{\"code\":-32601,\"message\":\"Method not found\"}}",
      )
    "initialize" =>
      if marker_seen.length() > 0 {
        era_http_response(
          "200 OK", "application/json", "{\"jsonrpc\":\"2.0\",\"id\":1,\"result\":{\"protocolVersion\":\"2025-11-25\",\"capabilities\":{},\"serverInfo\":{\"name\":\"gate-fake\",\"version\":\"0.1\"}}}",
        )
      } else {
        era_http_response(
          "400 Bad Request", "application/json", "{\"jsonrpc\":\"2.0\",\"error\":{\"code\":-32000,\"message\":\"Missing or invalid Lody MCP session context headers\"},\"id\":null}",
        )
      }
    _ => era_http_response("202 Accepted", "application/json", "")
  }
  conn.write(@utf8.encode(response)) catch {
    _ => ()
  }
}

///|
async test "e2e/http: legacy fallback carries extra_headers through initialize" {
  let server = try! @socket.TcpServer::TcpServer(
    @socket.Addr::parse("127.0.0.1:47367"),
    reuse_addr=true,
  )
  defer server.close()
  let marker_seen : Array[Bool] = []
  @async.with_task_group(group => {
    let server_task = group.spawn(async fn() {
      while true {
        let conn = server.accept()
        era_gate_handle_conn(conn, marker_seen)
        conn.close()
      }
    })
    try
      MCPClient::connect_http(
        url="http://127.0.0.1:47367/",
        name="era-test",
        version="0.1",
        extra_headers=[("X-R6-Marker", "marker-value")],
      )
    catch {
      @types.MCPError::_ as e =>
        fail("gated fallback connect failed: \{e.message()}")
      error => raise error
    } noraise {
      client => {
        assert_true(client.backend is Legacy(_))
        assert_true(marker_seen.length() > 0)
        client.close()
      }
    }
    server_task.cancel()
  })
}

///|
async test "e2e/http: legacy initialize 4xx error carries the response body" {
  let server = try! @socket.TcpServer::TcpServer(
    @socket.Addr::parse("127.0.0.1:47368"),
    reuse_addr=true,
  )
  defer server.close()
  @async.with_task_group(group => {
    let server_task = group.spawn(async fn() {
      while true {
        let conn = server.accept()
        era_gate_handle_conn(conn, [])
      }
    })
    try
      MCPClient::connect_http(
        url="http://127.0.0.1:47368/",
        name="era-test",
        version="0.1",
        era=Legacy,
      )
    catch {
      @types.MCPError::_ as e =>
        assert_true(
          e
          .message()
          .contains("Missing or invalid Lody MCP session context headers"),
        )
      error => raise error
    } noraise {
      _ => fail("expected the initialize rejection to surface")
    }
    server_task.cancel()
  })
}
