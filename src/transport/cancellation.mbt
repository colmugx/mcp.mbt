///|
fn transport_read_error(e : Error, p : String) -> Error {
  if @async.is_being_cancelled() {
    e
  } else {
    @types.ReadError(p + e.to_string())
  }
}

///|
fn transport_write_error(e : Error, p : String) -> Error {
  if @async.is_being_cancelled() {
    e
  } else {
    @types.WriteError(p + e.to_string())
  }
}
