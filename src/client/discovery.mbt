///|
pub async fn C::discover_result(s : Self) -> DiscoverResult {
  s.rpc_list("server/discover", "", v => {
    let r = DiscoverResult::from_json(v)
    s.server_capabilities = Some(r.capabilities)
    s.server_info = parse_server_info_from_result(v)
    r
  })
}
