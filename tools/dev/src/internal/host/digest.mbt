///|
/// Provides rotate right for bounded process evidence; malformed inputs return the documented empty or false result.
pub fn rotate_right(value : UInt32, count : Int32) -> UInt32 {
  (value >> count) | (value << (32 - count))
}

///|
/// Computes the lowercase SHA-256 digest of UTF-8 text without adding a newline.
/// The input is copied into a padded working buffer; no mutable input is retained.
pub fn sha256(text : String) -> String {
  sha256_hex(@utf8.encode(text))
}

///|
/// Computes lowercase SHA-256 for exact bytes. Inputs are copied and never retained.
pub fn sha256_hex(input : Bytes) -> String {
  let padded = (input.length() + 9 + 63) / 64 * 64
  let bytes : Array[UInt32] = Array::make(padded, 0)
  for i in 0..<input.length() {
    bytes[i] = input[i].to_uint()
  }
  bytes[input.length()] = 128
  let bits = input.length().to_uint64() * 8
  for i in 0..<8 {
    bytes[padded - 1 - i] = ((bits >> (8 * i)) & 255).to_uint()
  }
  let state : Array[UInt32] = [
    0x6a09e667, 0xbb67ae85, 0x3c6ef372, 0xa54ff53a, 0x510e527f, 0x9b05688c, 0x1f83d9ab,
    0x5be0cd19,
  ]
  let constants : Array[UInt32] = [
    0x428a2f98, 0x71374491, 0xb5c0fbcf, 0xe9b5dba5, 0x3956c25b, 0x59f111f1, 0x923f82a4,
    0xab1c5ed5, 0xd807aa98, 0x12835b01, 0x243185be, 0x550c7dc3, 0x72be5d74, 0x80deb1fe,
    0x9bdc06a7, 0xc19bf174, 0xe49b69c1, 0xefbe4786, 0x0fc19dc6, 0x240ca1cc, 0x2de92c6f,
    0x4a7484aa, 0x5cb0a9dc, 0x76f988da, 0x983e5152, 0xa831c66d, 0xb00327c8, 0xbf597fc7,
    0xc6e00bf3, 0xd5a79147, 0x06ca6351, 0x14292967, 0x27b70a85, 0x2e1b2138, 0x4d2c6dfc,
    0x53380d13, 0x650a7354, 0x766a0abb, 0x81c2c92e, 0x92722c85, 0xa2bfe8a1, 0xa81a664b,
    0xc24b8b70, 0xc76c51a3, 0xd192e819, 0xd6990624, 0xf40e3585, 0x106aa070, 0x19a4c116,
    0x1e376c08, 0x2748774c, 0x34b0bcb5, 0x391c0cb3, 0x4ed8aa4a, 0x5b9cca4f, 0x682e6ff3,
    0x748f82ee, 0x78a5636f, 0x84c87814, 0x8cc70208, 0x90befffa, 0xa4506ceb, 0xbef9a3f7,
    0xc67178f2,
  ]
  for block in 0..<(padded / 64) {
    let words : Array[UInt32] = Array::make(64, 0)
    for i in 0..<16 {
      let start = block * 64 + i * 4
      words[i] = (bytes[start] << 24) |
        (bytes[start + 1] << 16) |
        (bytes[start + 2] << 8) |
        bytes[start + 3]
    }
    for i in 16..<64 {
      let x = words[i - 15]
      let y = words[i - 2]
      words[i] = words[i - 16] +
        (rotate_right(x, 7) ^ rotate_right(x, 18) ^ (x >> 3)) +
        words[i - 7] +
        (rotate_right(y, 17) ^ rotate_right(y, 19) ^ (y >> 10))
    }
    let mut a = state[0]
    let mut b = state[1]
    let mut c = state[2]
    let mut d = state[3]
    let mut e = state[4]
    let mut f = state[5]
    let mut g = state[6]
    let mut h = state[7]
    for i in 0..<64 {
      let t1 = h +
        (rotate_right(e, 6) ^ rotate_right(e, 11) ^ rotate_right(e, 25)) +
        ((e & f) ^ ((e ^ 0xffffffff) & g)) +
        constants[i] +
        words[i]
      let t2 = (rotate_right(a, 2) ^ rotate_right(a, 13) ^ rotate_right(a, 22)) +
        ((a & b) ^ (a & c) ^ (b & c))
      h = g
      g = f
      f = e
      e = d + t1
      d = c
      c = b
      b = a
      a = t1 + t2
    }
    state[0] = state[0] + a
    state[1] = state[1] + b
    state[2] = state[2] + c
    state[3] = state[3] + d
    state[4] = state[4] + e
    state[5] = state[5] + f
    state[6] = state[6] + g
    state[7] = state[7] + h
  }
  let parts : Array[String] = []
  for word in state {
    let hex = word.to_string(radix=16)
    parts.push("0".repeat(8 - hex.length()) + hex)
  }
  parts.join("")
}
