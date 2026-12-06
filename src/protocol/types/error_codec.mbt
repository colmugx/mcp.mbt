///|
pub fn MCPError::from_jsonrpc_error(v : Json) -> Self raise MCPError {
  let f = w_obj(v)
  let code = JsonInteger::from_json(
    opt_r(f.get("code"), "Missing JSON-RPC error code"),
  )
  RemoteError(
    w_str(f, "message"),
    code~,
    data=f.get("data"),
    extensions=w_ext(f, ["code", "message", "data"]),
  )
}

///|
pub fn MCPError::to_jsonrpc_error(s : Self) -> Json {
  let f = match s {
    RemoteError(_, extensions~, ..) =>
      w_ext(extensions, ["code", "message", "data"])
    _ => Map([])
  }
  f["code"] = s.to_error_code().to_json()
  f["message"] = Json::string(s.message())
  w_pjson(f, "data", s.to_error_data())
  Json::object(f)
}
