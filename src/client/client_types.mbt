///|
pub using @types {
  type DiscoverResult,
  type CompletionResult,
  type CompletionReference,
  type CompletionArgument,
  type CompletionContext,
  type CompleteRequestParams,
}

///|
using @types {
  type MCPError,
  type RequestId,
  type ClientCapabilities,
  type ServerCapabilities,
  type ServerInfo,
  type CreateMessageResult,
  type ElicitationResult,
  type ElicitationRequest,
  type ElicitationCapabilities,
  type SamplingCapabilities,
  type RootCapabilities,
  type Root,
  type ProgressToken,
  type ProgressNotification,
  type CancelledNotification,
  type ResourceUpdatedNotification,
  type Notification,
  type ToolDefinition,
  type ToolResult,
  type ResultMetadata,
  type ResourceContents,
  type ResourceDefinition,
  type ResourceTemplateDefinition,
  type ResourceReadResult,
  type PromptDefinition,
  type GetPromptResult,
  type Icon,
  type ContentMetadata,
  type ListSkillsResult,
  type GetSkillResult,
  type Skill,
  type ReadResourceDirectoryResult,
  type JsonRpcRequest,
  type JsonInteger,
}

///|
using @transport {type AnyTransport, type HeaderSchemaValidation}

///|
type C = MCPClient

///|
type Err = MCPError

///|
type RId = RequestId

///|
type CCaps = ClientCapabilities

///|
type SCaps = ServerCapabilities

///|
type ElicitC = ElicitationCapabilities

///|
type SampC = SamplingCapabilities

///|
type RootC = RootCapabilities

///|
type PTok = ProgressToken

///|
type TDef = ToolDefinition

///|
type RMeta = ResultMetadata

///|
type GPRes = GetPromptResult

///|
type CompRef = CompletionReference

///|
type CompRes = CompletionResult

///|
type AnyT = AnyTransport

///|
type MapJ = Map[String, Json]

///|
type StrMap = Map[String, String]

///|
type ArrS = Array[String]

///|
type StrPair = (String, String)

///|
type SampH = (Json) -> Result[CreateMessageResult, Err]

///|
type RootsH = () -> Result[Array[Root], Err]

///|
type ElicitH = (Json) -> Result[ElicitationResult, Err]

///|
type TaskGroup = @async.TaskGroup

///|
#derive(Debug, Eq)
pub(all) struct ListToolsResult {
  tools : Array[TDef]
  next_cursor : String?
  metadata : RMeta
}

///|
pub type CallToolResult = ToolResult

///|
#derive(Debug, Eq)
pub(all) struct ListResourcesResult {
  resources : Array[ResourceDefinition]
  next_cursor : String?
  metadata : RMeta
}

///|
#derive(Debug, Eq)
pub(all) struct ReadResourceResult {
  contents : Array[ResourceContents]
  metadata : RMeta
}

///|
#derive(Debug, Eq)
pub(all) struct ListPromptsResult {
  prompts : Array[PromptDefinition]
  next_cursor : String?
  metadata : RMeta
}

///|
#derive(Debug, Eq)
pub(all) struct ResourceTemplate {
  uri_template : String
  name : String
  title : String?
  description : String?
  mime_type : String?
  icons : Array[Icon]?
  metadata : ContentMetadata
}

///|
#derive(Debug, Eq)
pub(all) struct ListResourceTemplatesResult {
  resource_templates : Array[ResourceTemplate]
  next_cursor : String?
  metadata : RMeta
}

///|
#derive(Debug, Eq)
pub(all) struct ListenFilter {
  tools_list_changed : Bool
  prompts_list_changed : Bool
  resources_list_changed : Bool
  resource_subscriptions : ArrS
}

///|
pub fn ListenFilter::default() -> Self {
  {
    tools_list_changed: true,
    prompts_list_changed: true,
    resources_list_changed: true,
    resource_subscriptions: [],
  }
}
