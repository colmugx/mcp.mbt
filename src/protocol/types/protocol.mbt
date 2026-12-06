///|
pub const ProtocolVersion : String = "2026-07-28"

///|
#derive(Debug, Eq)
pub(all) struct ServerInfo {
  name : String
  title : String?
  version : String
  description : String?
}

///|
#derive(Debug, Eq)
pub(all) struct ServerCapabilities {
  experimental : Map[String, Json]?
  logging : Map[String, Json]?
  completions : Map[String, Json]?
  tools : ToolCapabilities?
  resources : ResourceCapabilities?
  prompts : PromptCapabilities?
  extra_fields : Map[String, Json]
  extensions : Map[String, Json]?
}

///|
#derive(Debug, Eq)
pub(all) struct ToolCapabilities {
  list_changed : Bool?
  extra_fields : Map[String, Json]
}

///|
#derive(Debug, Eq)
pub(all) struct ResourceCapabilities {
  subscribe : Bool?
  list_changed : Bool?
  extra_fields : Map[String, Json]
}

///|
#derive(Debug, Eq)
pub(all) struct PromptCapabilities {
  list_changed : Bool?
  extra_fields : Map[String, Json]
}

///|
#derive(Debug)
pub(all) enum RequestId {
  Int(Int32)
  Number(JsonInteger)
  Str(String)
}

///|
pub fn RequestId::to_json_string(s : RequestId) -> String {
  match s {
    Int(n) => n.to_string()
    Number(n) => n.to_json_string()
    Str(v) => Json::string(v).stringify()
  }
}

///|
pub fn RequestId::to_json(s : RequestId) -> Json {
  match s {
    Int(v) => Json::number(v.to_double())
    Number(v) => v.to_json()
    Str(v) => Json::string(v)
  }
}

///|
pub fn RequestId::from_json(v : Json) -> RequestId raise MCPError {
  match v {
    String(s) => Str(s)
    Number(_, ..) => Number(JsonInteger::from_json(v))
    _ => raise InvalidRequest("Request id must be a string or JSON integer")
  }
}

///|
pub fn RequestId::key(s : RequestId) -> String {
  match s {
    Int(v) => "n:" + JsonInteger::from_int(v).canonical
    Number(v) => "n:" + v.canonical
    Str(v) => "s:" + v
  }
}

///|
pub impl Eq for RequestId with fn equal(s, o) {
  match (s, o) {
    (Int(a), Int(b)) => a == b
    (Str(a), Str(b)) => a == b
    (Number(a), Number(b)) => a.canonical == b.canonical
    (Int(a), Number(b)) | (Number(b), Int(a)) => b.as_int() == Some(a)
    _ => false
  }
}

///|
#derive(Debug, Eq)
pub(all) struct JsonRpcRequest {
  jsonrpc : String
  id : RequestId
  method_name : String
  params : Json
}

///|
#derive(Debug, Eq)
pub(all) struct PromptArgument {
  name : String
  title : String?
  description : String?
  required : Bool?
  extensions : Map[String, Json]
}

///|
#derive(Debug, Eq)
pub(all) struct PromptMessage {
  role : String
  content : ContentBlock
  extensions : Map[String, Json]
}

///|
#derive(Debug, Eq)
pub(all) struct GetPromptResult {
  description : String?
  messages : Array[PromptMessage]
  metadata : ResultMetadata
}

///|
pub fn JsonRpcRequest::from_json(j : Json) -> JsonRpcRequest raise MCPError {
  guard j is Object(o) else {
    raise InvalidRequest("Request must be a JSON object")
  }
  guard o.get("jsonrpc") is Some(String("2.0")) else {
    raise InvalidRequest("Missing or invalid 'jsonrpc' field")
  }
  guard o.get("id") is Some(id_v) else {
    raise InvalidRequest("Missing 'id' field")
  }
  guard o.get("method") is Some(String(m)) else {
    raise InvalidRequest("Missing or invalid 'method' field")
  }
  {
    jsonrpc: "2.0",
    id: RequestId::from_json(id_v),
    method_name: m,
    params: o.get("params").unwrap_or(null),
  }
}

///|
#derive(Eq, Debug)
pub(all) enum InputRequestKind {
  ElicitationCreate
  SamplingCreateMessage
  RootsList
}

///|
#derive(Eq, Debug)
pub(all) struct InputRequestEntry {
  method_name : InputRequestKind
  params : Json
}

///|
pub fn InputRequestKind::to_method(s : InputRequestKind) -> String {
  match s {
    ElicitationCreate => "elicitation/create"
    SamplingCreateMessage => "sampling/createMessage"
    RootsList => "roots/list"
  }
}

///|
#derive(Eq, Debug)
pub(all) enum SubscriptionNotificationKind {
  ToolsListChanged
  PromptsListChanged
  ResourcesListChanged
  ResourceUpdated(uri~ : String)
}
