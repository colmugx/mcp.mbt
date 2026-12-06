///|
async fn stall_after_accept_legacy(server : @socket.TcpServer) -> Unit {
  let conn = server.accept()
  ignore(conn)
  @async.sleep(3_600_000)
}

///|
async test "e2e/legacy: timeout during legacy send surfaces TimeoutError, not ReadError" {
  let server = try! @socket.TcpServer::TcpServer(
    @socket.Addr::parse("127.0.0.1:47345"),
    reuse_addr=true,
  )
  defer server.close()
  let transport = LegacyHttpSessionTransport::LegacyHttpSessionTransport(
    url="http://127.0.0.1:47345/",
    auth_token="",
  )
  @async.with_task_group(group => {
    let stall_task = group.spawn(async fn() {
      stall_after_accept_legacy(server)
    })
    try
      @async.with_timeout(500, async fn() {
        transport.send("{\"jsonrpc\":\"2.0\",\"id\":1,\"method\":\"ping\"}")
      })
    catch {
      e =>
        if e is @async.TimeoutError {
          ()
        } else {
          fail("expected TimeoutError, got translated error: \{e}")
        }
    } noraise {
      _ => fail("send unexpectedly completed against a stalling server")
    }
    stall_task.cancel()
  })
}

///|
async test "e2e/legacy: direct legacy send cancellation keeps identity at group boundary" {
  let server = try! @socket.TcpServer::TcpServer(
    @socket.Addr::parse("127.0.0.1:47346"),
    reuse_addr=true,
  )
  defer server.close()
  let transport = LegacyHttpSessionTransport::LegacyHttpSessionTransport(
    url="http://127.0.0.1:47346/",
    auth_token="",
  )
  let entered : @async.Queue[Unit] = @async.Queue(kind=Unbounded)
  @async.with_task_group(group => {
    let stall_task = group.spawn(async fn() {
      stall_after_accept_legacy(server)
    })
    let send_task = group.spawn(async fn() {
      entered.put(())
      transport.send("{\"jsonrpc\":\"2.0\",\"id\":1,\"method\":\"ping\"}")
    })
    let _ = entered.get()
    send_task.cancel()
    try {
      let _ = send_task.wait()
      let _ : Unit = fail("cancelled send completed normally")
    } catch {
      e =>
        if e is @async.WaitedTaskAlreadyCancelled {
          ()
        } else {
          fail("send cancellation lost its identity: \{e}")
        }
    } noraise {
      _ => fail("wait on cancelled send did not raise")
    }
    stall_task.cancel()
  })
}
