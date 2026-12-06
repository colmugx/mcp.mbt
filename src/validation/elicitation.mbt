///|
pub struct ElicitationValidator {
  priv form : CompiledSchema?
}

///|
pub fn ElicitationValidator::compile(
  req : Json,
) -> ElicitationValidator raise Err {
  let form = match @types.ElicitationRequest::from_json(owned_json(req)) {
    Form(_, requested_schema~, ..) =>
      Some(
        CompiledSchema::compile(requested_schema, "elicitation requestedSchema"),
      )
    Url(_, ..) => None
  }
  { form, }
}

///|
pub fn ElicitationValidator::check_response(
  s : Self,
  resp : Json,
) -> Unit raise Err {
  let r = @types.ElicitationResult::from_json(resp)
  match (s.form, r.action) {
    (Some(plan), @types.Accept) => {
      guard resp is Object(f) && f.get("content") is Some(c) else {
        raise @types.InvalidParams("Accepted form elicitation requires content")
      }
      plan.check_input(c)
    }
    _ =>
      ignore(
        if r.content is Some(_) {
          raise @types.InvalidParams(
            "Elicitation content is only allowed for accepted forms",
          )
        },
      )
  }
}
