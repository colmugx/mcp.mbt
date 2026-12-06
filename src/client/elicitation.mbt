///|
fn invoke_elicitation(h : ElicitH, params : Json) -> Json raise Err {
  let v = @validation.ElicitationValidator::compile(params)
  let j = unwrap_res(h(params)).to_json()
  v.check_response(j)
  j
}
