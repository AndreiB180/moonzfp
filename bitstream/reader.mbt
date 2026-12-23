///|
/// A cursor over a stream of bits, least significant bit first.
///
/// Reading past the end does not fail immediately: missing bits read as zero and
/// `overrun` turns true. Decoders therefore need a single check per block instead
/// of one per bit, and corrupt input can never cause an out-of-bounds access.
struct BitReader {
  data : BytesView
  // index of the next word to fetch; keeps counting past the end of `data`
  mut next_word : Int32
  mut pending : UInt32
  mut pending_bits : Int32
}

///|
/// Starts reading at the first bit of `data`.
pub fn BitReader::BitReader(data : BytesView) -> BitReader {
  { data, next_word: 0, pending: 0, pending_bits: 0, }
}

///|
fn BitReader::fetch(self : BitReader) -> UInt32 {
  let at = self.next_word * 4
  self.next_word += 1
  let length = self.data.length()
  if at + 4 <= length {
    self.data[at].to_uint() |
    (self.data[at + 1].to_uint() << 8) |
    (self.data[at + 2].to_uint() << 16) |
    (self.data[at + 3].to_uint() << 24)
  } else {
    let mut word = 0U
    for i in 0..<(length - at) {
      word = word | (self.data[at + i].to_uint() << (8 * i))
    }
    word
  }
}

///|
/// Number of bits consumed so far.
pub fn BitReader::position(self : BitReader) -> Int64 {
  self.next_word.to_int64() * 32L - self.pending_bits.to_int64()
}

///|
/// True once more bits were consumed than the stream holds.
pub fn BitReader::overrun(self : BitReader) -> Bool {
  self.position() > self.data.length().to_int64() * 8L
}

///|
/// Reads `count` bits, `0 <= count <= 32`.
pub fn BitReader::read_bits(self : BitReader, count : Int32) -> UInt32 {
  let have = self.pending_bits
  if count <= have {
    let value = self.pending
    self.pending_bits = have - count
    if count == 32 {
      self.pending = 0
      value
    } else {
      self.pending = value >> count
      value & ((1U << count) - 1U)
    }
  } else {
    // here 0 <= have < count <= 32
    let word = self.fetch()
    let value = self.pending | (word << have)
    let taken = count - have
    self.pending = if taken == 32 { 0 } else { word >> taken }
    self.pending_bits = 32 - taken
    if count == 32 {
      value
    } else {
      value & ((1U << count) - 1U)
    }
  }
}

///|
/// Reads `count` bits, `0 <= count <= 64`.
pub fn BitReader::read_bits64(self : BitReader, count : Int32) -> UInt64 {
  if count <= 32 {
    self.read_bits(count).to_uint64()
  } else {
    let low = self.read_bits(32).to_uint64()
    low | (self.read_bits(count - 32).to_uint64() << 32)
  }
}

///|
/// Consumes zero bits up to and including the next one bit, but at most `limit`
/// bits in total. Returns the number of zeros; a result smaller than `limit`
/// means that the terminating one bit was found and consumed.
pub fn BitReader::read_zero_run(self : BitReader, limit : Int32) -> Int32 {
  let mut zeros = 0
  while zeros < limit {
    if self.pending_bits == 0 {
      self.pending = self.fetch()
      self.pending_bits = 32
    }
    let left = limit - zeros
    let window = if left < self.pending_bits { left } else { self.pending_bits }
    let run = self.pending.ctz()
    if run < window {
      ignore(self.read_bits(run + 1))
      return zeros + run
    }
    ignore(self.read_bits(window))
    zeros += window
  }
  zeros
}

///|
/// Skips `count` bits.
pub fn BitReader::skip(self : BitReader, count : Int32) -> Unit {
  if count <= self.pending_bits {
    for left = count; left > 0; {
      let step = if left < 32 { left } else { 32 }
      ignore(self.read_bits(step))
      continue left - step
    }
  } else {
    let beyond = count - self.pending_bits
    self.next_word += beyond / 32
    self.pending = 0
    self.pending_bits = 0
    ignore(self.read_bits(beyond % 32))
  }
}

///|
/// Skips to the next multiple of 64 bits.
pub fn BitReader::align(self : BitReader) -> Unit {
  let used = (self.position() & 63L).to_int()
  if used > 0 {
    self.skip(64 - used)
  }
}

///|
/// Continues at the given bit, counted from the start of the data.
pub fn BitReader::seek(self : BitReader, position : Int64) -> Unit {
  self.next_word = (position / 32).to_int()
  self.pending = 0
  self.pending_bits = 0
  ignore(self.read_bits((position % 32).to_int()))
}
