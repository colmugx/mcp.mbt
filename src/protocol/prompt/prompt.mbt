///|
pub using @types {type PromptDefinition}

///|
#derive(Eq, Debug)
pub(all) enum PromptGetOutcome {
  Complete(@types.GetPromptResult)
  InputRequired(
    input_requests~ : Map[String, @types.InputRequestEntry],
    state~ : Json,
  )
}

///|
pub(open) trait Prompt {
  fn name(Self) -> String
  fn description(Self) -> String
  fn arguments(Self) -> Array[@types.PromptArgument]
  async fn get(Self, @runtime.RequestContext, Json) -> Result[
    @types.GetPromptResult,
    @types.MCPError,
  ]
}

///|
pub(open) trait PromptMRTR {
  fn name(Self) -> String
  fn description(Self) -> String
  fn arguments(Self) -> Array[@types.PromptArgument]
  async fn get(Self, @runtime.RequestContext, Json) -> Result[
    PromptGetOutcome,
    @types.MCPError,
  ]
}
