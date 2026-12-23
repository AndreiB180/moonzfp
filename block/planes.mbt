///|
/// The bits of up to 256 coefficients, transposed: row `k` holds bit `k` of every
/// coefficient, with coefficient `i` at bit `i % 32` of word `i / 32`.
///
/// The embedded coder below works on rows only. It is shared by all scalar types
/// and all block sizes.
priv struct BitPlanes {
  // number of coefficients
  size : Int32
  words_per_plane : Int32
  words : FixedArray[UInt32]
}

///|
fn BitPlanes::new(size~ : Int32, width~ : Int32) -> BitPlanes {
  let words_per_plane = (size + 31) / 32
  {
    size,
    words_per_plane,
    words: FixedArray::make(words_per_plane * width, 0),
  }
}

///|
fn BitPlanes::clear(self : BitPlanes) -> Unit {
  self.words.fill(0)
}

///|
/// Adds the bits of `word` to column `i`, starting at plane `base`.
fn BitPlanes::deposit(
  self : BitPlanes,
  i : Int32,
  base : Int32,
  word : UInt32,
) -> Unit {
  let stride = self.words_per_plane
  let bit = 1U << (i & 31)
  let first = base * stride + (i >> 5)
  let mut rest = word
  while rest != 0 {
    let at = first + rest.ctz() * stride
    self.words[at] = self.words[at] | bit
    rest = rest & (rest - 1)
  }
}

///|
/// Index of the first set bit of row `k` at or after `from`, or `size` if there is
/// none. Requires `from < size`.
fn BitPlanes::next_one(self : BitPlanes, k : Int32, from : Int32) -> Int32 {
  let row = k * self.words_per_plane
  let mut word_index = from >> 5
  let mut word = self.words[row + word_index] & (0xffffffffU << (from & 31))
  while word == 0 {
    word_index += 1
    if word_index == self.words_per_plane {
      return self.size
    }
    word = self.words[row + word_index]
  }
  word_index * 32 + word.ctz()
}

///|
/// Encodes the planes from `width - 1` down to `lowest`, stopping after `budget`
/// bits. Returns the number of bits written.
///
/// Within a plane, coefficients already known to be significant (the first `n` of
/// them) are written verbatim. The others are written as a sequence of group
/// tests: 0 when no one bits are left, otherwise 1 followed by the unary distance
/// to the next one bit.
fn BitPlanes::encode(
  self : BitPlanes,
  out : @bitstream.BitWriter,
  width~ : Int32,
  lowest~ : Int32,
  budget~ : Int32,
) -> Int32 {
  let size = self.size
  let mut left = budget
  let mut n = 0
  let mut k = width
  while left > 0 && k > lowest {
    k -= 1
    let row = k * self.words_per_plane
    let verbatim = if n < left { n } else { left }
    left -= verbatim
    for done = 0; done < verbatim; done = done + 32 {
      let count = if verbatim - done < 32 { verbatim - done } else { 32 }
      out.write_bits(self.words[row + (done >> 5)], count)
    }
    while left > 0 && n < size {
      left -= 1
      let next = self.next_one(k, n)
      if next == size {
        out.write_bits(0, 1)
        break
      }
      out.write_bits(1, 1)
      let zeros = next - n
      if zeros >= left {
        // out of bits before the terminator, or exactly at the last coefficient
        out.write_zeros(left)
        left = 0
      } else {
        out.write_zeros(zeros)
        left -= zeros
        // a one in the last position is implied by the group test
        if next < size - 1 {
          out.write_bits(1, 1)
          left -= 1
        }
      }
      n = next + 1
    }
  }
  budget - left
}

///|
/// Mirror image of `encode`; the planes must be clear. Returns the number of bits
/// read.
fn BitPlanes::decode(
  self : BitPlanes,
  input : @bitstream.BitReader,
  width~ : Int32,
  lowest~ : Int32,
  budget~ : Int32,
) -> Int32 {
  let size = self.size
  let mut left = budget
  let mut n = 0
  let mut k = width
  while left > 0 && k > lowest {
    k -= 1
    let row = k * self.words_per_plane
    let verbatim = if n < left { n } else { left }
    left -= verbatim
    for done = 0; done < verbatim; done = done + 32 {
      let count = if verbatim - done < 32 { verbatim - done } else { 32 }
      self.words[row + (done >> 5)] = input.read_bits(count)
    }
    while left > 0 && n < size {
      left -= 1
      if input.read_bits(1) == 0 {
        break
      }
      let limit = if left < size - 1 - n { left } else { size - 1 - n }
      let zeros = input.read_zero_run(limit)
      left -= if zeros < limit { zeros + 1 } else { zeros }
      n += zeros
      let at = row + (n >> 5)
      self.words[at] = self.words[at] | (1U << (n & 31))
      n += 1
    }
  }
  budget - left
}
