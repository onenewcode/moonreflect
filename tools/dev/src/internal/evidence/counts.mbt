///|
/// Verifies a positive child test total against exact retained logs; callers additionally validate their suite catalog before trusting child semantics.
pub async fn verified_test_total(
  data : @json.Json,
  directory : String,
) -> Int32? {
  if @host.get_string(data, "status") != "PASS" || !logs_valid(data, directory) {
    return None
  }
  let codes : Map[String, Int32] = Map([])
  for row in @host.get_array(data, "results") {
    codes.set(
      @host.get_string(row, "scenario_id"),
      @host.get_int(row, "expected_exit_code").unwrap_or(-1),
    )
  }
  let rows = match indexed_rows(data, codes) {
    Some(rows) => rows
    None => return None
  }
  let mut total = 0
  for _, row in rows {
    let count = @host.get_int(row, "executed_tests").unwrap_or(-1)
    if count < 0 || total > 2147483647 - count {
      return None
    }
    let output = @fs.read_text(
      directory + "/" + @host.get_string(row, "artifact"),
    ) catch {
      _ => return None
    }
    let (observed, valid) = @host.test_counts(output)
    if count != observed || (count > 0 && !valid) {
      return None
    }
    total = total + count
  }
  if total > 0 && @host.get_int(data, "executed_tests") == Some(total) {
    Some(total)
  } else {
    None
  }
}
