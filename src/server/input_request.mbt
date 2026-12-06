///|
fn validate_generated_input(e : InputRequestEntry) -> Unit raise Err {
  match e.method_name {
    @types.ElicitationCreate =>
      ignore(@validation.ElicitationValidator::compile(e.params))
    @types.SamplingCreateMessage =>
      ignore(@validation.check_sampling_request(e.params))
    @types.RootsList => @validation.check_roots_request(e.params)
  }
}
