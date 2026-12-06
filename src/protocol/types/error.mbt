///|
#derive(Debug, Eq)
pub(all) suberror TransportError {
  ConnectionClosed
  ReadError(String)
  WriteError(String)
  Timeout
  InvalidState(String)
  Unauthorized(String)
  Forbidden(String)
  HttpError(Int32, String)
}

///|
pub impl Show for TransportError with fn to_string(s) -> String {
  match s {
    ConnectionClosed => "Connection closed"
    ReadError(m) => "Read error: " + m
    WriteError(m) => "Write error: " + m
    Timeout => "Timeout"
    InvalidState(m) => "Invalid state: " + m
    Unauthorized(m) => "Unauthorized: " + m
    Forbidden(m) => "Forbidden: " + m
    HttpError(st, b) => "HTTP " + st.to_string() + " error, body: " + b
  }
}

///|
#derive(Debug, Eq)
pub(all) suberror MCPError {
  ParseError(String)
  InvalidRequest(String)
  MethodNotFound(String)
  InvalidParams(String)
  InternalError(String)
  TransportError(TransportError)
  ToolError(String)
  Cancelled(String)
  RemoteError(
    String,
    code~ : JsonInteger,
    data~ : Json?,
    extensions~ : Map[String, Json],
  )
  HeaderMismatch(String)
  MissingRequiredClientCapability(String, required~ : ClientCapabilities)
  UnsupportedProtocolVersion(
    String,
    supported~ : Array[String],
    requested~ : String,
  )
}

///|
pub fn MCPError::to_error_code(s : MCPError) -> JsonInteger {
  let c = match s {
    ParseError(_) => -32700
    InvalidRequest(_) => -32600
    MethodNotFound(_) => -32601
    InvalidParams(_) => -32602
    InternalError(_) | TransportError(_) => -32603
    ToolError(_) | Cancelled(_) => -32000
    RemoteError(_, code~, ..) => return code
    HeaderMismatch(_) => -32020
    MissingRequiredClientCapability(_, ..) => -32021
    UnsupportedProtocolVersion(_, ..) => -32022
  }
  JsonInteger::from_int(c)
}

///|
pub fn MCPError::message(s : MCPError) -> String {
  match s {
    ParseError(m)
    | InvalidRequest(m)
    | MethodNotFound(m)
    | InvalidParams(m)
    | InternalError(m)
    | ToolError(m)
    | Cancelled(m)
    | RemoteError(m, ..)
    | HeaderMismatch(m)
    | MissingRequiredClientCapability(m, ..)
    | UnsupportedProtocolVersion(m, ..) => m
    TransportError(te) => "Transport error: " + Show::to_string(te)
  }
}

///|
pub fn MCPError::to_error_data(s : MCPError) -> Json? {
  match s {
    RemoteError(_, data~, ..) => data
    UnsupportedProtocolVersion(_, supported~, requested~) =>
      Some({
        "supported": Json::array(supported.map(Json::string)),
        "requested": requested,
      })
    MissingRequiredClientCapability(_, required~) =>
      Some({ "requiredCapabilities": required.to_json() })
    _ => None
  }
}
