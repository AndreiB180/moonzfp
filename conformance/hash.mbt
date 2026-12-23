///|
/// Bob Jenkins's one-at-a-time hash over 32-bit words. 64-bit data is hashed as
/// two independent sequences of low and high halves.
priv struct Hasher {
  mut low : UInt32
  mut high : UInt32
}

///|
fn Hasher::Hasher() -> Hasher {
  { low: 0, high: 0, }
}

///|
fn mix(state : UInt32, word : UInt32) -> UInt32 {
  let h = state + word
  let h = h + (h << 10)
  h ^ (h >> 6)
}

///|
fn seal(state : UInt32) -> UInt32 {
  let h = state + (state << 3)
  let h = h ^ (h >> 11)
  h + (h << 15)
}

///|
fn Hasher::add(self : Hasher, value : UInt64) -> Unit {
  self.low = mix(self.low, value.to_uint())
  self.high = mix(self.high, (value >> 32).to_uint())
}

///|
fn Hasher::finish(self : Hasher) -> UInt64 {
  seal(self.low).to_uint64() | (seal(self.high).to_uint64() << 32)
}

///|
fn hash_stream(bytes : Bytes) -> UInt64 {
  let hasher = Hasher()
  for at = 0; at < bytes.length(); at = at + 8 {
    let mut word = 0UL
    for i in 0..<8 {
      word = word | (bytes[at + i].to_uint64() << (8 * i))
    }
    hasher.add(word)
  }
  hasher.finish()
}
