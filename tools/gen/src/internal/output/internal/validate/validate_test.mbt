///|
test "owned name header rejects empty, dot, dotdot, and manifest" {
  assert_false(@validate.valid_owned_name_header(0, false, false, false))
  assert_false(@validate.valid_owned_name_header(-1, false, false, false))
  assert_false(@validate.valid_owned_name_header(1, true, false, false))
  assert_false(@validate.valid_owned_name_header(2, false, true, false))
  assert_false(@validate.valid_owned_name_header(25, false, false, true))
  assert_true(@validate.valid_owned_name_header(19, false, false, false))
}

///|
test "owned name code unit allows safe ASCII and rejects path separators" {
  assert_true(@validate.is_allowed_owned_code_unit('A'.to_int()))
  assert_true(@validate.is_allowed_owned_code_unit('Z'.to_int()))
  assert_true(@validate.is_allowed_owned_code_unit('a'.to_int()))
  assert_true(@validate.is_allowed_owned_code_unit('z'.to_int()))
  assert_true(@validate.is_allowed_owned_code_unit('0'.to_int()))
  assert_true(@validate.is_allowed_owned_code_unit('9'.to_int()))
  assert_true(@validate.is_allowed_owned_code_unit('_'.to_int()))
  assert_true(@validate.is_allowed_owned_code_unit('.'.to_int()))
  assert_true(@validate.is_allowed_owned_code_unit('-'.to_int()))
  assert_false(@validate.is_allowed_owned_code_unit('/'.to_int()))
  assert_false(@validate.is_allowed_owned_code_unit('\\'.to_int()))
  assert_false(@validate.is_allowed_owned_code_unit(' '.to_int()))
  assert_false(@validate.is_allowed_owned_code_unit(0))
}

///|
test "step_owned_name is monotonic and rejects separators" {
  assert_true(@validate.step_owned_name(true, 'a'.to_int()))
  assert_false(@validate.step_owned_name(true, '/'.to_int()))
  assert_false(@validate.step_owned_name(true, '\\'.to_int()))
  assert_false(@validate.step_owned_name(false, 'a'.to_int()))
}

///|
test "hex digest validation accepts exact 64 lowercase hex digits" {
  assert_true(@validate.valid_hex_digest_length(64))
  assert_false(@validate.valid_hex_digest_length(63))
  assert_false(@validate.valid_hex_digest_length(65))
  assert_true(@validate.is_lower_hex_code_unit('0'.to_int()))
  assert_true(@validate.is_lower_hex_code_unit('9'.to_int()))
  assert_true(@validate.is_lower_hex_code_unit('a'.to_int()))
  assert_true(@validate.is_lower_hex_code_unit('f'.to_int()))
  assert_false(@validate.is_lower_hex_code_unit('g'.to_int()))
  assert_false(@validate.is_lower_hex_code_unit('A'.to_int()))
  assert_false(@validate.is_lower_hex_code_unit('F'.to_int()))
  assert_true(@validate.step_hex_digest(true, 'f'.to_int()))
  assert_false(@validate.step_hex_digest(true, 'F'.to_int()))
  assert_false(@validate.step_hex_digest(false, '0'.to_int()))
  assert_true(@validate.finish_hex_digest(64, true))
  assert_false(@validate.finish_hex_digest(64, false))
  assert_false(@validate.finish_hex_digest(63, true))
}
