///|
/// Linear congruential generator behind the 64-bit tests and the smooth arrays.
priv struct Random64 {
  mut state : UInt64
}

///|
fn Random64::Random64() -> Random64 {
  { state: 5, }
}

///|
/// Uniform in `[0, 2^63)`.
fn Random64::next(self : Random64) -> UInt64 {
  self.state = self.state * 2862933555777941757UL + 3037000493UL
  self.state & 0x7fffffffffffffffUL
}

///|
/// The generator of POSIX `rand48`, behind the 32-bit tests.
priv struct Random32 {
  mut state : UInt64
}

///|
fn Random32::Random32() -> Random32 {
  { state: 5, }
}

///|
/// Uniform in `[0, 2^31)`.
fn Random32::next(self : Random32) -> UInt32 {
  self.state = (self.state * 0x5deece66dUL + 0xbUL) & 0xffffffffffffUL
  (self.state >> 16).to_uint() & 0x7fffffff
}
