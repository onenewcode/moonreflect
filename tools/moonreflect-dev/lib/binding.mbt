///|
fn bound_path(name : String) -> Bool {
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
  for
    prefix in [
      "core/", "registry/", "access/", "conformance/", "benchmarks/", "tools/", "scripts/",
      "spec/fixtures/", "runtime/", "tests/fixtures/",
    ] {
    if name.has_prefix(prefix) {
      return true
    }
  }
  false
}

///|
async fn candidate_binding(root : String) -> (String, @json.Json) {
  // Draft runs include untracked source explicitly. A committed release binding
  // must also equal committed_binding, so these files cannot enter a release
  // without first becoming part of its exact Git tree.
  let tracked = command(root, [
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
    let digest = @gen.sha256_hex(@fs.read_binary(root + "/" + name))
    rows.push(
      json_object([("path", json_string(name)), ("sha256", json_string(digest))]),
    )
    lines.push(name + "\u0000" + digest + "\n")
  }
  (@gen.sha256(lines.join("")), @json.Json::array(rows))
}

///|
async fn committed_binding(root : String, revision : String) -> String {
  let tracked = command(root, [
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
    let content = command(root, ["git", "show", revision + ":" + name])
    if content.code != 0 {
      return ""
    }
    // Git blobs are bytes. Decoding stdout and re-encoding it would silently
    // change invalid UTF-8 and permit a different committed tree to compare equal.
    let digest = @gen.sha256_hex(content.bytes)
    lines.push(name + "\u0000" + digest + "\n")
  }
  @gen.sha256(lines.join(""))
}

///|
fn manifest_digest(manifest : @json.Json) -> String? {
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
    let path = get_string(row, "path")
    let digest = get_string(row, "sha256")
    if map.length() != 2 ||
      !safe_relative(path) ||
      !bound_path(path) ||
      !hex_digest(digest, 64) ||
      (previous != "" && path <= previous) {
      return None
    }
    previous = path
    lines.push(path + "\u0000" + digest + "\n")
  }
  Some(@gen.sha256(lines.join("")))
}

///|
fn report_binding_valid(
  data : @json.Json,
  reference : @json.Json,
  committed~ : Bool = true,
) -> Bool {
  let candidate = get_string(reference, "candidate_sha256")
  let revision = get_string(reference, "source_revision")
  let contract = get_string(reference, "contract_revision")
  hex_digest(revision, 40) &&
  hex_digest(contract, 64) &&
  hex_digest(candidate, 64) &&
  get_string(data, "source_revision") == revision &&
  get_string(data, "contract_revision") == contract &&
  get_string(data, "candidate_sha256") == candidate &&
  get_value(data, "candidate_manifest") ==
  get_value(reference, "candidate_manifest") &&
  manifest_digest(get_value(data, "candidate_manifest")) == Some(candidate) &&
  (!committed || get_string(data, "candidate_state") == "committed")
}

///|
