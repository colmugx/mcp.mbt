# MCP Streamable HTTP example

Two native executables that talk to each other over **Streamable HTTP**
(MCP 2026-07-28): `cmd/server` serves JSON-RPC at `POST /mcp`, `cmd/client`
connects, discovers capabilities, lists tools and calls them.

The server exposes two tools:

- `now()` — a fixed timestamp, so output is deterministic
- `reverse(text)` — returns the reversed text

## Run

Install the [MoonBit CLI](https://www.moonbitlang.com/download) and clone this
repository with submodules. From the repository root:

```sh
git submodule update --init --recursive
moon update
cd examples/http
```

Start the server in one terminal:

```sh
moon run cmd/server
```

It prints `serving MCP on http://127.0.0.1:4240/mcp` and keeps running.

Then run the client in another terminal:

```sh
moon run cmd/client
```

Expected output:

```
supported versions: 2026-07-28
tools: now, reverse
now: 2026-07-28T00:00:00Z
reverse: desserts
```

## Notes

- Port 4240 is the same endpoint the [client/host example](../client/README.mbt.md)
  probes as its optional `remote` connection, so running this server first turns
  that `[remote] failed` message into `[remote] connected` with `remote.now` and
  `remote.reverse` available through the host.
- `run_http` handles plain JSON responses and, for requests that need
  server-sent events (progress notifications, MRTR input requests), switches
  that request to an SSE stream. There is no separate SSE-only transport to
  configure.
- The server binds `127.0.0.1` only and has no authentication. See
  [`AuthConfig`](../../public/docs/03-server-guide.md#authentication) before
  exposing an HTTP server to other hosts.
- The root [`moon.work`](../../moon.work) makes this module resolve the local
  SDK, so no published version is fetched during development.
