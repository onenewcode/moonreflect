///|
/// Immutable inclusive limits for one invocation. The node count is shared by
/// every input occurrence and the one successful or rejected output. Depth,
/// collection size and UTF-8 byte limits apply locally at each value root.
struct CallLimits {
  count : Int32
  limits : @access.SnapshotLimits
}

///|
/// Set 0 through 256 positional arguments and the snapshot limits for values.
/// Other counts fail at Registration with `LimitExceeded` and an empty path.
/// A zero argument limit still permits a zero-argument function.
pub fn CallLimits::new(
  max_arguments : Int32,
  snapshot_limits : @access.SnapshotLimits,
) -> Result[CallLimits, CallError] {
  if max_arguments < 0 || max_arguments > MAX_ARGUMENTS {
    return Err(registration_error(LimitExceeded, None))
  }
  Ok({ count: max_arguments, limits: snapshot_limits, })
}

///|
/// Permit 256 arguments, depth 64 (root 0), 100000 logical nodes in total,
/// 10000 children per collection and 1048576 UTF-8 bytes per string.
pub fn CallLimits::default() -> CallLimits {
  { count: MAX_ARGUMENTS, limits: @access.SnapshotLimits::default(), }
}

///|
/// Return the maximum input array length, checked even before authorization.
pub fn CallLimits::max_arguments(self : CallLimits) -> Int32 {
  self.count
}

///|
/// Return the immutable configured snapshot limits before any node charges.
pub fn CallLimits::snapshot_limits(self : CallLimits) -> @access.SnapshotLimits {
  self.limits
}

///|
/// A synchronous, monotone request shared across aliases. It can prevent entry
/// into a business function at a framework checkpoint. It cannot interrupt a
/// running callback, roll back state or suppress a result after entry.
struct CancelToken {
  mut requested : Bool
}

///|
/// Create an independent token with cancellation clear. Use a fresh token for
/// a subsequent invocation after cancellation.
pub fn CancelToken::new() -> CancelToken {
  { requested: false, }
}

///|
/// Permanently request cancellation on this token. Repeating the request has
/// no additional effect. This operation provides no cross-thread synchronization.
pub fn CancelToken::cancel(self : CancelToken) -> Unit {
  self.requested = true
}

///|
/// Report whether cancellation was requested. Only a call receipt tells the
/// caller whether execution actually began.
pub fn CancelToken::is_cancelled(self : CancelToken) -> Bool {
  self.requested
}
