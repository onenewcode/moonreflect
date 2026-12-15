///|
test "starts_with and overlap invariants" {
  assert_true(@preflight.prefix_length_admissible(3, 0))
  assert_true(@preflight.prefix_length_admissible(3, 3))
  assert_false(@preflight.prefix_length_admissible(2, 3))
  assert_true(@preflight.starts_with_reflexive(0))
  assert_true(@preflight.starts_with_reflexive(4))
  assert_true(@preflight.starts_with_transitive(5, 3, 1))
  assert_false(@preflight.paths_overlap(false, false))
  assert_true(@preflight.paths_overlap(true, false))
  assert_true(@preflight.paths_overlap(false, true))
  assert_true(@preflight.paths_overlap(true, true))
  assert_true(@preflight.paths_overlap_symmetric(true, false))
  assert_true(@preflight.paths_overlap_symmetric(false, false))
}

///|
test "request preflight precedence" {
  // Global edit limit beats path limit, invalid grant, and empty patch.
  assert_eq(
    @preflight.classify_request_preflight(5, 4, true, false),
    @preflight.GlobalEditLimitExceeded,
  )
  // Path limit beats invalid grant and empty patch.
  assert_eq(
    @preflight.classify_request_preflight(2, 4, true, false),
    @preflight.PathLimitExceeded,
  )
  // Invalid grant beats empty patch.
  assert_eq(
    @preflight.classify_request_preflight(0, 4, false, false),
    @preflight.GrantUnavailable,
  )
  // Empty patch rejected when grant is valid and limits pass.
  assert_eq(
    @preflight.classify_request_preflight(0, 4, false, true),
    @preflight.EmptyPatch,
  )
  // Valid non-empty request admitted.
  assert_eq(
    @preflight.classify_request_preflight(2, 4, false, true),
    @preflight.Admit,
  )
  // Target path validation.
  assert_false(@preflight.valid_patch_target(0, false))
  assert_false(@preflight.valid_patch_target(2, true))
  assert_true(@preflight.valid_patch_target(2, false))
}
