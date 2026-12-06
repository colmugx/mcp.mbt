///|
#derive(Debug, Eq)
pub(all) struct ClientInfo {
  name : String
  title : String?
  version : String
}

///|
#derive(Debug, Eq)
pub(all) struct ClientCapabilities {
  experimental : Map[String, Json]?
  roots : RootCapabilities?
  sampling : SamplingCapabilities?
  elicitation : ElicitationCapabilities?
  extra_fields : Map[String, Json]
  extensions : Map[String, Json]?
}

///|
#derive(Debug, Eq)
pub(all) struct RootCapabilities {
  list_changed : Bool?
  extra_fields : Map[String, Json]
}

///|
#derive(Debug, Eq)
pub(all) struct SamplingCapabilities {
  context : Map[String, Json]?
  tools : Map[String, Json]?
  extra_fields : Map[String, Json]
}

///|
#derive(Debug, Eq)
pub(all) struct ElicitationCapabilities {
  form : Map[String, Json]?
  url : Map[String, Json]?
  extra_fields : Map[String, Json]
}

///|
#derive(Debug, Eq)
pub(all) struct Root {
  uri : String
  name : String?
}

///|
#derive(Debug, Eq)
pub(all) struct SamplingMessage {
  role : Role
  content : SamplingContent
  meta : Map[String, Json]?
  extensions : Map[String, Json]
}

///|
#derive(Debug, Eq)
pub(all) struct CreateMessageRequest {
  messages : Array[SamplingMessage]
  max_tokens : JsonInteger
  model_preferences : ModelPreferences?
  system_prompt : String?
  include_context : SamplingContext?
  temperature : JsonNumber?
  stop_sequences : Array[String]?
  metadata : Map[String, Json]?
  tools : Array[ToolDefinition]?
  tool_choice : ToolChoice?
  extensions : Map[String, Json]
}

///|
#derive(Debug, Eq)
pub(all) struct CreateMessageResult {
  role : Role
  model : String
  content : SamplingContent
  stop_reason : String?
  meta : Map[String, Json]?
  extensions : Map[String, Json]
}

///|
#derive(Debug, Eq)
pub(all) enum ElicitationRequest {
  Form(
    String,
    requested_schema~ : Json,
    explicit_mode~ : Bool,
    meta~ : Map[String, Json]?,
    extensions~ : Map[String, Json],
  )
  Url(
    String,
    url~ : String,
    elicitation_id~ : String?,
    meta~ : Map[String, Json]?,
    extensions~ : Map[String, Json],
  )
}

///|
#derive(Debug, Eq)
pub(all) struct ElicitationResult {
  action : ElicitationAction
  content : Map[String, ElicitationValue]?
  extensions : Map[String, Json]
}

///|
#derive(Debug, Eq)
pub(all) struct ProgressNotification {
  progress_token : ProgressToken
  progress : JsonNumber
  total : JsonNumber?
  message : String?
  extra_fields : Map[String, Json]
}

///|
#derive(Debug, Eq)
pub(all) struct CancelledNotification {
  request_id : RequestId
  reason : String?
}

///|
#derive(Debug, Eq)
pub(all) struct ResourceUpdatedNotification {
  uri : String
}
