///|
pub using @tool {
  get_number,
  get_optional_number,
  get_optional_string,
  get_string,
  trait Tool,
  type ToolResult,
  type ToolCallOutcome,
  type ParamDef,
}

///|
pub using @core {
  trait Params,
  type JsonSchema,
  type ToolError,
  tool_fn,
  simple_tool,
}

///|
pub using @runtime {
  type RequestContext,
  type Principal,
  type CancellationToken,
  type ProgressReporter,
  type RequestCancelled,
}

///|
pub using @types {
  type MCPError,
  type TransportError,
  type RequestId,
  type JsonInteger,
  type JsonNumber,
  type JsonRpcRequest,
  type ServerInfo,
  type ServerCapabilities,
  type ToolDefinition,
  type ToolAnnotations,
  type ResultMetadata,
  type CacheScope,
  type CompletionReference,
  type CompletionArgument,
  type CompletionContext,
  type CompleteRequestParams,
  type CompletionResult,
  type InputRequestEntry,
  type InputRequestKind,
  type ContentBlock,
  type ContentMetadata,
  type Annotations,
  type Role,
  type Icon,
  type IconTheme,
  type ResourceContents,
  type ResourceData,
  type ResourceLinkData,
}

///|
using @types {
  type ClientCapabilities,
  type ToolCapabilities,
  type ResourceCapabilities,
  type PromptCapabilities,
  type ProgressToken,
  type SubscriptionNotificationKind,
  type Skill,
  type SkillResource,
  type PromptArgument,
  type GetPromptResult,
}

///|
using @resource {
  trait Resource,
  trait ResourceMRTR,
  type ResourceDefinition,
  type ResourceTemplateDefinition,
  type ResourceReadResult,
  type ResourceReadOutcome,
}

///|
using @prompt {
  trait Prompt,
  trait PromptMRTR,
  type PromptDefinition,
  type PromptGetOutcome,
}

///|
type S = MCPServer

///|
type Err = MCPError

///|
type RId = RequestId

///|
type Ctx = RequestContext

///|
type Tok = CancellationToken

///|
type QStr = @aqueue.Queue[String]

///|
type MapJ = Map[String, Json]

///|
type InReqs = Map[String, InputRequestEntry]

///|
type PArgs = Array[PromptArgument]

///|
type ToolH = async (Ctx, Json) -> Result[ToolCallOutcome, Err]

///|
type SimpleToolH = async (Ctx, Json) -> Result[ToolResult, Err]

///|
type ResH = async (Ctx, Json) -> Result[ResourceReadOutcome, Err]

///|
type SimpleResH = async (Ctx) -> Result[ResourceReadResult, Err]

///|
type PromptH = async (Ctx, Json) -> Result[PromptGetOutcome, Err]

///|
type SimplePromptH = async (Ctx, Json) -> Result[GetPromptResult, Err]

///|
type CompH = async (Ctx, CompleteRequestParams) -> Result[CompletionResult, Err]
