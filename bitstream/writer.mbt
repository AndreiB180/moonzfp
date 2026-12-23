///|
/// An append-only stream of bits, least significant bit first.
///
/// Bits are collected in 32-bit words because that is the widest integer that is
/// cheap on every MoonBit backend (JavaScript has no native 64-bit integer). The
/// finished stream is nevertheless padded to 64 bits, which is the word size the
/// reference implementation uses by default, so the bytes are identical.
struct BitWriter {
  mut words : FixedArray[UInt32]
  mut length : Int32
  mut pending : UInt32
  mut pending_bits : Int32
}

///|
/// Creates an empty stream. `capacity_bits` is only a hint; the stream grows on
/// demand and can never overflow its buffer.
pub fn BitWriter::BitWriter(capacity_bits~ : Int32 = 1024) -> BitWriter {
  let words = if capacity_bits < 32 { 1 } else { capacity_bits / 32 + 1 }
  { words: FixedArray::make(words, 0), length: 0, pending: 0, pending_bits: 0, }
}

///|
fn BitWriter::push_word(self : BitWriter, word : UInt32) -> Unit {
  if self.length == self.words.length() {
    let grown : FixedArray[UInt32] = FixedArray::make(self.length * 2, 0)
    self.words.blit_to(grown, len=self.length)
    self.words = grown
  }
  self.words[self.length] = word
  self.length += 1
}

///|
/// Number of bits written so far.
pub fn BitWriter::position(self : BitWriter) -> Int64 {
  self.length.to_int64() * 32L + self.pending_bits.to_int64()
}

///|
/// Appends the `count` low bits of `value`, `0 <= count <= 32`. Higher bits of
/// `value` are ignored.
pub fn BitWriter::write_bits(
  self : BitWriter,
  value : UInt32,
  count : Int32,
) -> Unit {
  let value = if count < 32 { value & ((1U << count) - 1U) } else { value }
  let used = self.pending_bits
  let pending = self.pending | (value << used)
  let total = used + count
  if total < 32 {
    self.pending = pending
    self.pending_bits = total
  } else {
    self.push_word(pending)
    // `used == 0` implies that the whole value went into the pushed word
    self.pending = if used == 0 { 0 } else { value >> (32 - used) }
    self.pending_bits = total - 32
  }
}

///|
/// Appends the `count` low bits of `value`, `0 <= count <= 64`.
pub fn BitWriter::write_bits64(
  self : BitWriter,
  value : UInt64,
  count : Int32,
) -> Unit {
  if count <= 32 {
    self.write_bits(value.to_uint(), count)
  } else {
    self.write_bits(value.to_uint(), 32)
    self.write_bits((value >> 32).to_uint(), count - 32)
  }
}

///|
/// Appends `count` zero bits.
pub fn BitWriter::write_zeros(self : BitWriter, count : Int32) -> Unit {
  for left = count; left > 0; {
    let step = if left < 32 { left } else { 32 }
    self.write_bits(0, step)
    continue left - step
  }
}

///|
/// Pads the stream with zero bits up to the next multiple of 64 bits.
pub fn BitWriter::align(self : BitWriter) -> Unit {
  let used = (self.length & 1) * 32 + self.pending_bits
  if used > 0 {
    self.write_zeros(64 - used)
  }
}

///|
/// Aligns the stream and returns its contents, a multiple of 8 bytes.
pub fn BitWriter::finish(self : BitWriter) -> Bytes {
  self.align()
  let out : FixedArray[Byte] = FixedArray::make(self.length * 4, 0)
  for i in 0..<self.length {
    out.unsafe_write_uint32_le(i * 4, self.words[i])
  }
  out.unsafe_reinterpret_as_bytes()
}
