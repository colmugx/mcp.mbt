///|
pub fn decimal_highest_place(
  digits_length : Int32,
) -> Int32 where {
  proof_require: digits_length >= 1,
  proof_ensure: result => result == digits_length - 1,
  proof_ensure: result => result >= 0,
} {
  digits_length - 1
}

///|
pub fn decimal_tail_order(
  left_length : Int32,
  right_length : Int32,
) -> Int32 where {
  proof_require: left_length >= 1,
  proof_require: right_length >= 1,
  proof_ensure: result => result == left_length - right_length,
  proof_ensure: result => (result == 0) == (left_length == right_length),
  proof_ensure: result => (result > 0) == (left_length > right_length),
} {
  left_length - right_length
}
