///|
/// Classification of ADR-0002 request preflight checks in strict precedence
/// order: global edit limit, per-edit path limit, write grant validity,
/// non-empty patch, then admission.
#derive(Eq, Debug)
pub(all) enum RequestCheckDecision {
  Admit
  GlobalEditLimitExceeded
  PathLimitExceeded
  GrantUnavailable
  EmptyPatch
}

///|
/// Classify a mutation request according to ADR-0002 precedence rules:
/// 1. Global `edit_count > max_edits` takes precedence over all per-edit,
///    grant, and empty-patch checks.
/// 2. Any edit path exceeding `max_path` takes precedence over grant validity
///    and empty-patch checks.
/// 3. Invalid write grant takes precedence over empty-patch rejection.
/// 4. Empty patch (`edit_count == 0`) is rejected.
/// 5. Otherwise the request is admitted for per-edit authorization and overlap
///    checks.
pub fn classify_request_preflight(
  edit_count : Int32,
  max_edits : Int32,
  path_limit_exceeded : Bool,
  grant_valid : Bool,
) -> RequestCheckDecision where {
  proof_require: 0 <= edit_count && 0 <= max_edits && max_edits <= 256,
  proof_ensure: result => {
    if edit_count > max_edits {
      match result {
        GlobalEditLimitExceeded => true
        _ => false
      }
    } else if path_limit_exceeded {
      match result {
        PathLimitExceeded => true
        _ => false
      }
    } else if !grant_valid {
      match result {
        GrantUnavailable => true
        _ => false
      }
    } else if edit_count == 0 {
      match result {
        EmptyPatch => true
        _ => false
      }
    } else {
      match result {
        Admit => true
        _ => false
      }
    }
  },
} {
  if edit_count > max_edits {
    GlobalEditLimitExceeded
  } else if path_limit_exceeded {
    PathLimitExceeded
  } else if !grant_valid {
    GrantUnavailable
  } else if edit_count == 0 {
    EmptyPatch
  } else {
    Admit
  }
}

///|
/// Validate a single edit target path: it must be non-empty and must not end
/// with a `Case` segment.
pub fn valid_patch_target(
  path_len : Int32,
  ends_with_case : Bool,
) -> Bool where {
  proof_require: 0 <= path_len,
  proof_ensure: result => result == (path_len > 0 && !ends_with_case),
} {
  path_len > 0 && !ends_with_case
}
