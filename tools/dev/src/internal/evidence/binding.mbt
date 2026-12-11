///|
/// Selects candidate-bound source/configuration paths: workspace and contract files, runtime, tools, and all tests. Markdown is excluded; no fixture catalog is consulted.
pub fn bound_path(name : String) -> Bool {
  if name == "moon.mod" ||
    name == "moon.work" ||
    name == "moon.lock" ||
    name == "spec/contract.md" ||
    name == "spec/schema-format.md" {
    return true
  }
  if name.has_suffix(".md") {
    return false
  }
  for prefix in ["tools/", "tests/", "runtime/"] {
    if name.has_prefix(prefix) {
      return true
    }
  }
  false
}

///|
/// Hashes sorted tracked and untracked nonignored candidate source bytes. Returns the aggregate SHA256 and exact path/digest manifest; missing tracked files or nonregular entries fail.
pub async fn candidate_binding(root : String) -> (String, @json.Json) {
  // Draft runs include untracked source explicitly. A committed release binding
  // must also equal committed_binding, so these files cannot enter a release
  // without first becoming part of its exact Git tree.
  let tracked = @host.command(root, [
    "git", "ls-files", "--cached", "--others", "--exclude-standard", "-z",
  ])
  if tracked.code != 0 {
    fail("cannot enumerate tracked candidate")
  }
  let names : Array[String] = []
  for name in tracked.output.split("\u0000") {
    let name = name.to_owned()
    if name != "" && bound_path(name) && @fs.exists(root + "/" + name) {
      names.push(name)
    } else if name != "" && bound_path(name) {
      fail("tracked candidate file is missing")
    }
  }
  names.sort()
  let rows : Array[@json.Json] = []
  let lines : Array[String] = []
  for name in names {
    if @fs.kind(root + "/" + name, follow_symlink=false) != Regular {
      fail("candidate contains non-regular file")
    }
    let digest = @host.sha256_hex(@fs.read_binary(root + "/" + name))
    rows.push(
      @host.json_object([
        ("path", @host.json_string(name)),
        ("sha256", @host.json_string(digest)),
      ]),
    )
    lines.push(name + "\u0000" + digest + "\n")
  }
  (@host.sha256(lines.join("")), @json.Json::array(rows))
}

///|
/// Hashes exact Git blob bytes for the selected revision using the same path filter and order as candidate_binding. Returns the empty string if Git enumeration or blob loading fails.
pub async fn committed_binding(root : String, revision : String) -> String {
  let tracked = @host.command(root, [
    "git", "ls-tree", "-r", "-z", "--name-only", revision,
  ])
  if tracked.code != 0 {
    return ""
  }
  let names : Array[String] = []
  for view in tracked.output.split("\u0000") {
    let name = view.to_owned()
    if name != "" && bound_path(name) {
      names.push(name)
    }
  }
  names.sort()
  let lines : Array[String] = []
  for name in names {
    let content = @host.command(root, ["git", "show", revision + ":" + name])
    if content.code != 0 {
      return ""
    }
    // Git blobs are bytes. Decoding stdout and re-encoding it would silently
    // change invalid UTF-8 and permit a different committed tree to compare equal.
    let digest = @host.sha256_hex(content.bytes)
    lines.push(name + "\u0000" + digest + "\n")
  }
  @host.sha256(lines.join(""))
}

///|
/// Recomputes a nonempty sorted candidate manifest digest. Rejects unknown keys, unsafe/unbound/duplicate paths, malformed hashes, and unsorted rows with None.
pub fn manifest_digest(manifest : @json.Json) -> String? {
  let rows = match manifest {
    Array(rows) => rows
    _ => return None
  }
  if rows.is_empty() {
    return None
  }
  let mut previous = ""
  let lines : Array[String] = []
  for row in rows {
    let map = match row {
      Object(map) => map
      _ => return None
    }
    let path = @host.get_string(row, "path")
    let digest = @host.get_string(row, "sha256")
    if map.length() != 2 ||
      !@host.safe_relative(path) ||
      !bound_path(path) ||
      !@host.hex_digest(digest, 64) ||
      (previous != "" && path <= previous) {
      return None
    }
    previous = path
    lines.push(path + "\u0000" + digest + "\n")
  }
  Some(@host.sha256(lines.join("")))
}

///|
/// Requires matching HEAD, contract hash, source hash, and full valid source manifest. By default the child must be committed; committed=false permits draft comparisons only.
pub fn report_binding_valid(
  data : @json.Json,
  reference : @json.Json,
  committed~ : Bool = true,
) -> Bool {
  let candidate = @host.get_string(reference, "candidate_sha256")
  let revision = @host.get_string(reference, "source_revision")
  let contract = @host.get_string(reference, "contract_revision")
  @host.hex_digest(revision, 40) &&
  @host.hex_digest(contract, 64) &&
  @host.hex_digest(candidate, 64) &&
  @host.get_string(data, "source_revision") == revision &&
  @host.get_string(data, "contract_revision") == contract &&
  @host.get_string(data, "candidate_sha256") == candidate &&
  @host.get_value(data, "candidate_manifest") ==
  @host.get_value(reference, "candidate_manifest") &&
  manifest_digest(@host.get_value(data, "candidate_manifest")) ==
  Some(candidate) &&
  (!committed || @host.get_string(data, "candidate_state") == "committed")
}
