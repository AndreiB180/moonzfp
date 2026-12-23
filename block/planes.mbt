///|
/// The bits of up to 256 coefficients, transposed: row `k` holds bit `k` of every
/// coefficient, with coefficient `i` at bit `i % 32` of word `i / 32`.
///
/// Only 32 planes are held at a time. 64-bit coefficients take two rounds, high
/// halves first; the second one is skipped if the first uses up the bits of the
/// block.
///
/// The embedded coder below works on rows only. It is shared by all scalar types
/// and all block sizes.
priv struct BitPlanes {
  // number of coefficients
  size : Int32
  words_per_plane : Int32
  words : FixedArray[UInt32]
  // state of the coder, kept from one round to the next: bits left for the block,
  // and the number of coefficients already known to be significant
  mut left : Int32
  mut known : Int32
}

///|
fn BitPlanes::new(size~ : Int32) -> BitPlanes {
  let words_per_plane = (size + 31) / 32
  {
    size,
    words_per_plane,
    words: FixedArray::make(words_per_plane * 32, 0),
    left: 0,
    known: 0,
  }
}

///|
/// Starts a block of at most `budget` bits.
fn BitPlanes::start(self : BitPlanes, budget~ : Int32) -> Unit {
  self.left = budget
  self.known = 0
}

///|
/// Replaces the planes by those of `halves`, except for the bits not in `mask`.
fn BitPlanes::store(
  self : BitPlanes,
  halves : FixedArray[UInt32],
  mask : UInt32,
) -> Unit {
  let words = self.words
  let stride = self.words_per_plane
  words.fill(0)
  for i in 0..<self.size {
    let bit = 1U << (i & 31)
    let word = i >> 5
    let mut rest = halves[i] & mask
    while rest != 0 {
      let at = word + rest.ctz() * stride
      words[at] = words[at] | bit
      rest = rest & (rest - 1)
    }
  }
}

///|
/// Inverse of `store`.
fn BitPlanes::load(self : BitPlanes, halves : FixedArray[UInt32]) -> Unit {
  let words = self.words
  let stride = self.words_per_plane
  halves.fill(0)
  for k in 0..<32 {
    let bit = 1U << k
    for w in 0..<stride {
      let mut rest = words[k * stride + w]
      while rest != 0 {
        let i = w * 32 + rest.ctz()
        halves[i] = halves[i] | bit
        rest = rest & (rest - 1)
      }
    }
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
/// Encodes the planes from 31 down to `lowest`, stopping when no bits are left.
///
/// Within a plane, coefficients already known to be significant (the first `n` of
/// them) are written verbatim. The others are written as a sequence of group
/// tests: 0 when no one bits are left, otherwise 1 followed by the unary distance
/// to the next one bit.
fn BitPlanes::encode(
  self : BitPlanes,
  out : @bitstream.BitWriter,
  lowest~ : Int32,
) -> Unit {
  let size = self.size
  let mut left = self.left
  let mut n = self.known
  let mut k = 32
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
      let zeros = next - n
      if zeros < left && next < size - 1 && zeros <= 30 {
        // the common case in one step: 1, zeros, 1
        out.write_bits(1U | (2U << zeros), zeros + 2)
        left -= zeros + 1
      } else {
        out.write_bits(1, 1)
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
      }
      n = next + 1
    }
  }
  self.left = left
  self.known = n
}

///|
/// Mirror image of `encode`. Planes that are not read are zero.
fn BitPlanes::decode(
  self : BitPlanes,
  input : @bitstream.BitReader,
  lowest~ : Int32,
) -> Unit {
  let words = self.words
  words.fill(0)
  let size = self.size
  let mut left = self.left
  let mut n = self.known
  let mut k = 32
  while left > 0 && k > lowest {
    k -= 1
    let row = k * self.words_per_plane
    let verbatim = if n < left { n } else { left }
    left -= verbatim
    for done = 0; done < verbatim; done = done + 32 {
      let count = if verbatim - done < 32 { verbatim - done } else { 32 }
      words[row + (done >> 5)] = input.read_bits(count)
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
      words[at] = words[at] | (1U << (n & 31))
      n += 1
    }
  }
  self.left = left
  self.known = n
}
