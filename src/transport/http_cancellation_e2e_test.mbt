///|
async fn stall_after_accept(server : @socket.TcpServer) -> Unit {
  let conn = server.accept()
  ignore(conn)
  @async.sleep(3_600_000)
}

///|
async test "e2e/http: timeout during send surfaces TimeoutError, not ReadError" {
  let server = try! @socket.TcpServer::TcpServer(
    @socket.Addr::parse("127.0.0.1:47341"),
    reuse_addr=true,
  )
  defer server.close()
  @async.with_task_group(group => {
    let stall_task = group.spawn(async fn() { stall_after_accept(server) })
    let client = @transport.HttpClientTransport::HttpClientTransport(
      "http://127.0.0.1:47341/",
    )
    try
      @async.with_timeout(500, async fn() {
        client.send("{\"jsonrpc\":\"2.0\",\"id\":1,\"method\":\"ping\"}")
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
async test "cancelled task error is recognized by is_cancellation_error" {
  @async.with_task_group(group => {
    let sleeper = group.spawn(async fn() { @async.sleep(3_600_000) })
    sleeper.cancel()
    try {
      let _ = sleeper.wait()
      let _ : Unit = fail("cancelled task completed normally")
    } catch {
      e =>
        if e is @async.WaitedTaskAlreadyCancelled {
          ()
        } else {
          fail("cancellation error not recognized: \{e}")
        }
    } noraise {
      _ => fail("wait on cancelled task did not raise")
    }
  })
}

///|
async test "e2e/http: direct send cancellation keeps identity at group boundary" {
  let server = try! @socket.TcpServer::TcpServer(
    @socket.Addr::parse("127.0.0.1:47342"),
    reuse_addr=true,
  )
  defer server.close()
  let entered : @async.Queue[Unit] = @async.Queue(kind=Unbounded)
  @async.with_task_group(group => {
    let stall_task = group.spawn(async fn() { stall_after_accept(server) })
    let client = @transport.HttpClientTransport::HttpClientTransport(
      "http://127.0.0.1:47342/",
    )
    let send_task = group.spawn(async fn() {
      entered.put(())
      client.send("{\"jsonrpc\":\"2.0\",\"id\":1,\"method\":\"ping\"}")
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
