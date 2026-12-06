///|
let echo_script : String =
  #|let buf = ''
  #|process.stdin.on('data', (d) => {
  #|  buf += d
  #|  let i
  #|  while ((i = buf.indexOf('\n')) >= 0) {
  #|    const line = buf.slice(0, i)
  #|    buf = buf.slice(i + 1)
  #|    if (line.trim()) process.stdout.write(line + '\n')
  #|  }
  #|})
  #|process.stdin.on('end', () => process.exit(0))

///|
extern "js" fn node_exec_path() -> String =
  #| () => globalThis.process.execPath

///|
async test "e2e/stdio: stdio client: send/receive round-trip and graceful close" {
  let transport = StdioClientTransport::StdioClientTransport(
    cmd=node_exec_path(),
    args=["-e", echo_script],
  )
  @async.with_task_group(group => {
    transport.start(group)
    let request = "{\"jsonrpc\":\"2.0\",\"id\":1,\"method\":\"test/echo\",\"params\":{}}"
    transport.send(request)
    match @async.with_timeout_opt(10000, async fn() { transport.receive() }) {
      Some(Some(line)) => inspect(line, content=request)
      _ => fail("expected echo line, got EOF or timeout")
    }
    let exit = transport.exit
    transport.close()
    match exit {
      Some(promise) =>
        match @async.with_timeout_opt(10000, async fn() { promise.wait() }) {
          Some(exit_info) => inspect(exit_info.code, content="0")
          None => fail("child did not exit within 10s of stdin EOF")
        }
      None => fail("transport did not expose an exit promise")
    }
  })
}

///|
async test "e2e/stdio: stdio client: state contract after close and on invalid use" {
  let transport = StdioClientTransport::StdioClientTransport(
    cmd=node_exec_path(),
    args=["-e", echo_script],
  )
  transport.close()
  match @async.with_timeout_opt(1000, async fn() { transport.receive() }) {
    Some(None) => ()
    _ => fail("receive after close must return None")
  }
  try transport.send("{}") catch {
    @types.InvalidState(_) => ()
    e => fail("expected InvalidState, got \{e}")
  } noraise {
    _ => fail("send after close must raise InvalidState")
  }
  let fresh = StdioClientTransport::StdioClientTransport(cmd=node_exec_path())
  try fresh.send("{}") catch {
    @types.InvalidState(_) => ()
    e => fail("expected InvalidState, got \{e}")
  } noraise {
    _ => fail("send before start must raise InvalidState")
  }
  @async.with_task_group(group => fresh.start(group))
  try fresh.send("not-json") catch {
    @types.WriteError(_) => ()
    e => fail("expected WriteError, got \{e}")
  } noraise {
    _ => fail("invalid JSON-RPC message must raise WriteError")
  }
  fresh.close()
  let twice = StdioClientTransport::StdioClientTransport(cmd=node_exec_path(), args=[
    "-e", echo_script,
  ])
  @async.with_task_group(group => twice.start(group))
  try @async.with_task_group(group => twice.start(group)) catch {
    @types.InvalidState(_) => ()
    e => fail("expected InvalidState, got \{e}")
  } noraise {
    _ => fail("double start must raise InvalidState")
  }
  twice.close()
}

///|
async test "e2e/stdio: stdio client: task group cancellation terminates the child" {
  let transport = StdioClientTransport::StdioClientTransport(
    cmd=node_exec_path(),
    args=["-e", echo_script],
  )
  let failed_as_expected = @async.with_timeout_opt(8000, async fn() {
    try {
      @async.with_task_group(group => {
        transport.start(group)
        group.spawn_bg(() => {
          @async.sleep(300)
          raise @types.InvalidState("cancel the group on purpose")
        })
        @async.sleep(8000)
      })
      false
    } catch {
      @types.InvalidState(_) => true
      e => fail("group failed with unexpected error: \{e}")
    }
  })
  match failed_as_expected {
    Some(true) => ()
    Some(false) => fail("group finished without the expected cancellation")
    None => fail("group teardown hung past 8s (watchdog deadlocked?)")
  }
  match transport.exit {
    Some(promise) =>
      match @async.with_timeout_opt(5000, async fn() { promise.wait() }) {
        Some(exit_info) =>
          assert_true(
            exit_info.code == 0 || exit_info.code == -1,
            msg="child must exit gracefully (0) or be killed (-1), got \{exit_info.code}",
          )
        None => fail("child still alive 5s after group cancellation")
      }
    None => fail("transport lost its exit promise")
  }
}

///|
async test "e2e/stdio: stdio client: self-exiting child ends the watchdog without failing the group" {
  let transport = StdioClientTransport::StdioClientTransport(
    cmd=node_exec_path(),
    args=["-e", "setTimeout(() => process.exit(3), 150)"],
  )
  try {
    match
      @async.with_timeout_opt(8000, async fn() {
        @async.with_task_group(group => {
          transport.start(group)
          @async.sleep(1000)
        })
        true
      }) {
      Some(true) => ()
      _ => fail("group did not complete after child self-exit")
    }
  } catch {
    e => fail("group must not fail when the child exits by itself: \{e}")
  }
  match transport.exit {
    Some(promise) =>
      match @async.with_timeout_opt(5000, async fn() { promise.wait() }) {
        Some(exit_info) => inspect(exit_info.code, content="3")
        None => fail("exit promise did not settle after child self-exit")
      }
    None => fail("transport lost its exit promise")
  }
}

///|
test "legacy dummy StdioTransport constructs without abort" {
  let dummy = StdioTransport::StdioTransport()
  inspect(dummy.closed, content="false")
}
