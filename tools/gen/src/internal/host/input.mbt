///|
/// One completely read UTF-8 input. text is decoded into a fresh immutable string,
/// source is a sanitized relative diagnostic label, and bytes is its exact byte
/// count for the caller's aggregate input budget. No schema has been parsed.
pub struct SourceInput {
  text : String
  source : String
  bytes : Int32
}

///|
/// Data describing a failed input read. Stat, Open and Read identify filesystem
/// phases; Utf8 rejects invalid encoding; Limit rejects a byte budget overrun.
/// Every payload is only the safe relative source label, never an exception or
/// absolute filesystem path. The caller decides its schema diagnostic mapping.
pub enum InputFailure {
  Stat(String)
  Open(String)
  Read(String)
  Utf8(String)
  Limit(String)
}

///|
/// Reads one input up to max_bytes bytes, inclusive. The caller supplies its
/// remaining nonnegative aggregate budget. Streaming checks precede buffer
/// accumulation, so growth after stat cannot bypass the budget. Failures are
/// ordinary data for mapping into a caller's domain; no output files are created.
pub async fn read_input(
  path : String,
  max_bytes : Int32,
) -> Result[SourceInput, InputFailure] {
  let mut total = 0
  let source = diagnostic_source(path)
  let size = @fs.file_size(path) catch {
    _ => return Err(InputFailure::Stat(source))
  }
  if size > (max_bytes - total).to_int64() {
    return Err(InputFailure::Limit(source))
  }
  let file = @fs.open(path, mode=ReadOnly) catch {
    _ => return Err(InputFailure::Open(source))
  }
  let chunks : Array[Bytes] = []
  let buffer : Array[Byte] = Array::make(8192, 0)
  let mut length = 0
  while true {
    let count = file.read_into(buffer.mut_view()) catch {
      _ => {
        file.close()
        return Err(InputFailure::Read(source))
      }
    }
    if count == 0 {
      break
    }
    if count > max_bytes - total {
      file.close()
      return Err(InputFailure::Limit(source))
    }
    total = total + count
    length = length + count
    chunks.push(Bytes::from_array(buffer[:count]))
  }
  file.close()
  let bytes : Array[Byte] = Array::make(length, 0)
  let mut offset = 0
  for chunk in chunks {
    for byte in chunk {
      bytes[offset] = byte
      offset = offset + 1
    }
  }
  let text = @utf8.decode(Bytes::from_array(bytes)) catch {
    _ => return Err(InputFailure::Utf8(source))
  }
  Ok({ text, source, bytes: total, })
}

///|
/// Returns a lexical path relative to the invocation directory. Equal basenames
/// in different directories remain distinct; no absolute host path is emitted.
/// Separators in diagnostics are `/` on every host. A different Windows drive
/// has no relative path, so its parent is represented by a content digest.
pub fn diagnostic_source(path : String) -> String {
  let target = @path.Path(path)
  let base = @path.Path(@env.current_dir().unwrap_or("."))
  let relative = target.relative(base~) catch { _ => target }
  if relative.is_absolute() {
    "external/" +
    sha256(target.dirname().to_string())[:16].to_owned() +
    "/" +
    target.basename().to_owned()
  } else if relative.to_string().is_empty() {
    "."
  } else {
    relative.to_string().replace_all(old="\\", new="/")
  }
}
