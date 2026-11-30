///| Http_compliance I/O configuration tests — native/wasm only.
/// On js, HttpTransport is an abort stub (see unimplemented_js.mbt), so these
/// tests are gated by moon.pkg targets.
/// (HttpTransport constructor tests live in transport_io_test.mbt.)

///| =====================================================

///| Request _meta Validation (real round trips)

///|
/// =====================================================

///|
/// Block until a TCP connect to `addr` succeeds; connection-refused just
/// means the HttpTransport server task has not bound its port yet. Distinct
/// name from sse_flush_e2e_test's `wait_for_listen` (both compile on native).
#cfg(target="native")
async fn await_http_listen(
  addr : @socket.Addr,
  timeout_ms~ : Int32 = 5000,
) -> Unit {
  let deadline = @async.now() + timeout_ms.to_int64()
  while true {
    let probe = Some(@socket.Tcp::connect(addr)) catch { _ => None }
    match probe {
      Some(tcp) => {
        tcp.close()
        return
      }
      None =>
        if @async.now() > deadline {
          fail("server did not bind within \{timeout_ms}ms")
        } else {
          @async.sleep(20)
        }
    }
  }
}

///|
/// A request POST missing the required `params._meta` fields is malformed:
/// the server must answer HTTP 400 with an `Invalid params` (-32602)
/// JSON-RPC error body echoing the request id, and must not surface the
/// request to the application. A compliant POST still flows through.
#cfg(target="native")
async test "e2e/http: compliance: POST without required _meta gets 400 + -32602 with id" {
  let transport = @transport.HttpTransport::HttpTransport(
    port=47351,
    endpoint_path="/mcp",
  )
  let client = @transport.HttpClientTransport::HttpClientTransport(
    "http://127.0.0.1:47351/mcp",
  )
  // The client derives every required header from the body; only `_meta` is
  // absent, so the header checks pass and the _meta gate is what fires.
  let missing_meta = "{\"jsonrpc\":\"2.0\",\"id\":9007199254740993,\"method\":\"ping\",\"params\":{}}"
  let with_meta = "{\"jsonrpc\":\"2.0\",\"id\":42,\"method\":\"ping\",\"params\":{\"_meta\":{\"io.modelcontextprotocol/protocolVersion\":\"2026-07-28\",\"io.modelcontextprotocol/clientCapabilities\":{}}}}"
  let final_response = "{\"jsonrpc\":\"2.0\",\"id\":42,\"result\":{\"ok\":true}}"
  @async.with_task_group(group => {
    group.spawn_bg(async fn() {
      match transport.receive_request() {
        Some((_message, reply)) => reply.put(final_response) catch { _ => () }
        None => fail("compliant request never reached the app")
      }
    })
    let server_task = group.spawn(async fn() {
      transport.start() catch {
        _ => ()
      }
    })
    await_http_listen(@socket.Addr::parse("127.0.0.1:47351"))
    try
      @async.with_timeout(3000, async fn() { client.send(missing_meta) })
    catch {
      e =>
        if e is @types.TransportError::HttpError(400, err_body) {
          let json = @validation.parse_json(err_body)
          if json is Object(obj) {
            @debug.assert_eq(
              @transport.request_id_from_json(json).map(fn(id) {
                id.stringify()
              }),
              Some("9007199254740993"),
            )
            match obj.get("error") {
              Some(Object(rpc_err)) => {
                match rpc_err.get("code") {
                  Some(Number(n, ..)) => @debug.assert_eq(n.to_int(), -32602)
                  _ => fail("400 body error code is not -32602: \{err_body}")
                }
                match rpc_err.get("message") {
                  Some(String(m)) => assert_true(m.contains("_meta"))
                  _ => fail("400 body has no error message: \{err_body}")
                }
              }
              _ => fail("400 body has no error object: \{err_body}")
            }
          } else {
            fail("400 body is not a JSON object: \{err_body}")
          }
        } else {
          fail("expected HttpError(400, ...), got: \{e}")
        }
    } noraise {
      _ => fail("missing-_meta POST unexpectedly succeeded")
    }
    let (status, malformed_body) = origin_probe_post(
      "http://127.0.0.1:47351/mcp",
      "{\"jsonrpc\":\"2.0\",\"id\":9007199254740993,",
      origin="http://localhost",
    )
    assert_eq(status, 400)
    let malformed = @validation.parse_json(malformed_body)
    assert_true(
      malformed
      is { "id"? : None, "error": { "code": Number(-32700, ..), .. }, .. },
    )
    // Compliant POST: reaches the app and returns its response verbatim.
    group.spawn_bg(async fn() { client.send(with_meta) catch { _ => () } })
    match @async.with_timeout_opt(3000, async fn() { client.receive() }) {
      Some(Some(resp)) => @debug.assert_eq(resp, final_response)
      _ => fail("compliant request never got its response")
    }
    server_task.cancel()
  })
}

///|
/// Raw POST carrying an explicit `Origin` header (HttpClientTransport never
/// sets one), returning `(status, body)` so the e2e below can probe the
/// origin gate directly.
#cfg(target="native")
async fn origin_probe_post(
  url : String,
  body : String,
  origin~ : String,
) -> (Int32, String) {
  let body_bytes = @utf8.encode(body)
  let headers : @http.Headers = Default::default()
  headers["Content-Type"] = "application/json"
  headers["Content-Length"] = body_bytes.length().to_string()
  headers["MCP-Protocol-Version"] = @types.ProtocolVersion
  headers["Mcp-Method"] = "ping"
  headers["Origin"] = origin
  let client = @http.post_stream(url, headers~)
  defer client.close()
  client.write(body_bytes) catch {
    e => fail("origin probe write failed: \{Repr(e)}")
  }
  client.flush_partial_data()
  let response = client.end_request()
  let body_str = @utf8.decode(client.read_all()) catch { _ => "" }
  (response.code, body_str)
}

///|
/// Unauthenticated servers still validate Origin (spec
/// basic/transports/streamable-http#security-endpoint): a cross-origin POST
/// is rejected with 403 before reaching the application, while a loopback
/// origin and a request without an Origin header (non-browser client) are
/// processed normally.
#cfg(target="native")
async test "e2e/http: compliance: unauthenticated server rejects cross-origin POST with 403" {
  let transport = @transport.HttpTransport::HttpTransport(
    port=47352,
    endpoint_path="/mcp",
  )
  let client = @transport.HttpClientTransport::HttpClientTransport(
    "http://127.0.0.1:47352/mcp",
  )
  let with_meta = "{\"jsonrpc\":\"2.0\",\"id\":51,\"method\":\"ping\",\"params\":{\"_meta\":{\"io.modelcontextprotocol/protocolVersion\":\"2026-07-28\",\"io.modelcontextprotocol/clientCapabilities\":{}}}}"
  let final_response = "{\"jsonrpc\":\"2.0\",\"id\":51,\"result\":{\"ok\":true}}"
  @async.with_task_group(group => {
    // Application side: serve the two requests that pass the origin gate
    // (the loopback-origin POST and the no-Origin POST). The cross-origin
    // POST must never surface here.
    group.spawn_bg(async fn() {
      for _ in 0..<2 {
        match transport.receive_request() {
          Some((_message, reply)) => reply.put(final_response) catch { _ => () }
          None => fail("origin-passing request never reached the app")
        }
      }
    })
    let server_task = group.spawn(async fn() {
      transport.start() catch {
        _ => ()
      }
    })
    await_http_listen(@socket.Addr::parse("127.0.0.1:47352"))
    // Cross-origin browser request: 403, never reaches the application.
    let (evil_code, evil_body) = origin_probe_post(
      "http://127.0.0.1:47352/mcp",
      with_meta,
      origin="https://evil.com",
    )
    @debug.assert_eq(evil_code, 403)
    assert_true(evil_body.contains("invalid_origin"))
    // Loopback origin on an arbitrary port: default policy allows it.
    let (loop_code, loop_body) = origin_probe_post(
      "http://127.0.0.1:47352/mcp",
      with_meta,
      origin="http://localhost:57123",
    )
    @debug.assert_eq(loop_code, 200)
    @debug.assert_eq(loop_body, final_response)
    // No Origin header at all: non-browser client, normal processing.
    group.spawn_bg(async fn() { client.send(with_meta) catch { _ => () } })
    match @async.with_timeout_opt(3000, async fn() { client.receive() }) {
      Some(Some(resp)) => @debug.assert_eq(resp, final_response)
      _ => fail("no-Origin request never got its response")
    }
    server_task.cancel()
  })
}

///|
#cfg(target="native")
async test "e2e/http: compliance: registry-aware mirrored headers reject before dispatch with HTTP 400 HeaderMismatch" {
  let transport = @transport.HttpTransport::HttpTransport(port=47355)
  transport.set_tool_schema_resolver(fn(name) {
    if name == "mirror" {
      Some(
        Json::object({
          "type": "object",
          "properties": {
            "tenant": { "type": "string", "x-mcp-header": "Tenant" },
          },
        }),
      )
    } else {
      None
    }
  })
  let request = Json::object({
    "jsonrpc": "2.0",
    "id": 73,
    "method": "tools/call",
    "params": {
      "name": "mirror",
      "arguments": { "tenant": "世界" },
      "_meta": {
        "io.modelcontextprotocol/protocolVersion": @types.ProtocolVersion,
        "io.modelcontextprotocol/clientCapabilities": {},
      },
    },
  }).stringify()
  let final_response = Json::object({
    "jsonrpc": "2.0",
    "id": 73,
    "result": { "resultType": "complete", "content": [] },
  }).stringify()
  let dispatched = Ref(0)
  @async.with_task_group(group => {
    let server = group.spawn(() => transport.start() catch { _ => () })
    group.spawn_bg(() => {
      match transport.receive_request() {
        Some((message, reply)) => {
          assert_eq(message, request)
          dispatched.val += 1
          reply.put(final_response)
        }
        None => fail("valid mirrored call was not dispatched")
      }
    })
    await_http_listen(@socket.Addr::parse("127.0.0.1:47355"))
    for
      extra_headers in [
        [],
        [("Mcp-Param-Tenant", "other")],
        [("Mcp-Param-Tenant", "=?base64?invalid?=")],
      ] {
      let client = @transport.HttpClientTransport::HttpClientTransport(
        "http://127.0.0.1:47355/mcp",
        extra_headers~,
      )
      try @async.with_timeout(3000, () => client.send(request)) catch {
        @types.TransportError::HttpError(400, body) => {
          let error = @json.parse(body)
          assert_true(
            error
            is {
              "id": Number(73, ..),
              "error": { "code": Number(-32020, ..), .. },
              ..
            },
          )
        }
        error => fail("expected HTTP 400 HeaderMismatch, got \{Repr(error)}")
      } noraise {
        _ => fail("invalid mirrored headers must not reach the handler")
      }
      client.close()
      assert_eq(dispatched.val, 0)
    }
    let client = @transport.HttpClientTransport::HttpClientTransport(
      "http://127.0.0.1:47355/mcp",
      extra_headers=[
        ("MCP-PARAM-TENANT", @transport.encode_base64_sentinel("世界")),
        ("Mcp-Param-Unrecognized", "=?base64?invalid?="),
      ],
    )
    @async.with_timeout(3000, () => client.send(request))
    assert_eq(client.receive(), Some(final_response))
    assert_eq(dispatched.val, 1)
    client.close()
    server.cancel()
  })
}

///|
#cfg(target="native")
async test "e2e/http: decoded queue reuses parsed body and preserves authenticated envelope" {
  let transport = @transport.HttpTransport::HttpTransport(
    port=47356,
    endpoint_path="/mcp",
  )
  // Preserve the exact wire spelling of a JSON-RPC id beyond JS safe integers.
  let request = "{\"jsonrpc\":\"2.0\",\"id\":9007199254740993,\"method\":\"tools/list\",\"params\":{\"_meta\":{\"io.modelcontextprotocol/protocolVersion\":\"2026-07-28\",\"io.modelcontextprotocol/clientCapabilities\":{}}}}"
  let response = "{\"jsonrpc\":\"2.0\",\"id\":9007199254740993,\"result\":{\"resultType\":\"complete\",\"tools\":[]}}"
  @async.with_timeout(5000, () => {
    @async.with_task_group(group => {
      let server = group.spawn(() => transport.start() catch { _ => () })
      await_http_listen(@socket.Addr::parse("127.0.0.1:47356"))
      group.spawn_bg(() => {
        let decoded = transport.receive_decoded_request().unwrap()
        assert_eq(decoded.envelope.message, request)
        assert_eq(decoded.parsed, @validation.parse_json(request))
        assert_true(decoded.envelope.principal is None)
        decoded.envelope.reply.put(response)
      })
      let client = @transport.HttpClientTransport::HttpClientTransport(
        "http://127.0.0.1:47356/mcp",
      )
      defer client.close()
      client.send(request)
      assert_eq(client.receive(), Some(response))
      server.cancel()
    })
  })
}

///|
#cfg(target="native")
async test "e2e/http: queued error replies preserve status and exact wire body" {
  let transport = @transport.HttpTransport::HttpTransport(port=47404)
  let request = "{\"jsonrpc\":\"2.0\",\"id\":1,\"method\":\"ping\",\"params\":{\"_meta\":{\"io.modelcontextprotocol/protocolVersion\":\"2026-07-28\",\"io.modelcontextprotocol/clientCapabilities\":{}}}}"
  let replies = [
    (
      "{ \"jsonrpc\":\"2.0\", \"id\":1, \"error\":{\"code\":-32601,\"message\":\"test\"} }",
      404,
    ),
    (
      "{ \"jsonrpc\":\"2.0\", \"id\":1, \"error\":{\"code\":-32602,\"message\":\"test\"} }",
      200,
    ),
  ]
  @async.with_timeout(5000, () => {
    @async.with_task_group(group => {
      let server = group.spawn(() => transport.start())
      await_http_listen(@socket.Addr::parse("127.0.0.1:47404"))
      group.spawn_bg(() => {
        for (reply, _) in replies {
          transport.receive_authenticated_request().unwrap().reply.put(reply)
        }
      })
      for entry in replies {
        let (reply, expected_status) = entry
        let (status, body) = origin_probe_post(
          "http://127.0.0.1:47404/mcp",
          request,
          origin="http://localhost",
        )
        assert_eq(status, expected_status)
        assert_eq(body, reply)
      }
      server.cancel()
    })
  })
}
