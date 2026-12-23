///|
/// The four numbers that control the size and the precision of a compressed block.
/// Every compression mode is a combination of them.
#derive(Eq, Debug)
pub(all) struct Limits {
  /// A block is padded with zeros to at least this many bits.
  min_bits : Int32
  /// A block is cut off after this many bits. Must have room for the exponent.
  max_bits : Int32
  /// Maximum number of bit planes, 1 to 64.
  max_precision : Int32
  /// Bit planes below `2^min_exponent` are dropped (floating-point blocks only).
  /// Any value below `Limits::lossless_exponent` selects the lossless codec.
  min_exponent : Int32
}

///|
/// Exponent of the smallest positive double. The reference implementation calls it
/// `ZFP_MIN_EXP`.
pub const LEAST_EXPONENT : Int32 = -1074

///|
/// Whether the lossless codec is selected.
pub fn Limits::lossless(self : Limits) -> Bool {
  self.min_exponent < LEAST_EXPONENT
}

///|
/// Bits left for the bit planes after `used` bits of exponent and flags. A limit
/// that is smaller than those is no limit at all: the reference subtracts unsigned
/// numbers, which wraps around. Files with such limits exist, because zfpy 1.0.1
/// writes them at rates that leave no room for the exponent.
fn Limits::budget(self : Limits, used : Int32) -> Int32 {
  if used <= self.max_bits {
    self.max_bits - used
  } else {
    0x7fffffff
  }
}

///|
/// A lossy mode met an infinity or a NaN. The reference implementation has
/// undefined behaviour here.
pub suberror NonFinite

///|
/// Encodes and decodes one block at a time. The caller exchanges elements through
/// `values`, a dense block of `4^rank` lanes with the first index varying fastest.
pub struct BlockCodec[L] {
  values : FixedArray[L]
  priv work : FixedArray[L]
  priv check : FixedArray[L]
  priv planes : BitPlanes
  // coefficients by halves, in coefficient order and in base minus two
  priv low : FixedArray[UInt32]
  priv high : FixedArray[UInt32]
  priv order : Bytes
  priv rank : Int32
  priv size : Int32
  priv limits : Limits
}

///|
/// Allocates a codec for blocks of `4^rank` elements, `1 <= rank <= 4`. It can be
/// reused for any number of blocks.
pub fn[L : Lane] BlockCodec::BlockCodec(
  rank~ : Int32,
  limits~ : Limits,
) -> BlockCodec[L] {
  let size = 1 << (2 * rank)
  {
    values: FixedArray::make(size, L::zero()),
    work: FixedArray::make(size, L::zero()),
    check: FixedArray::make(size, L::zero()),
    planes: BitPlanes::new(size~),
    low: FixedArray::make(size, 0),
    high: FixedArray::make(size, 0),
    order: coefficient_order(rank),
    rank,
    size,
    limits,
  }
}

///|
fn max(a : Int32, b : Int32) -> Int32 {
  if a > b {
    a
  } else {
    b
  }
}

///|
fn min(a : Int32, b : Int32) -> Int32 {
  if a < b {
    a
  } else {
    b
  }
}

///|
/// Encodes `values` as integers. In lossy modes 32-bit integers must stay within
/// 31 bits and 64-bit ones within 63 bits, or the transform may overflow.
pub fn[L : Lane] BlockCodec::encode_integers(
  self : BlockCodec[L],
  out : @bitstream.BitWriter,
) -> Unit {
  self.values.blit_to(self.work, len=self.size)
  let used = if self.limits.lossless() {
    self.encode_lossless(out, used=0)
  } else {
    self.encode_lossy(out, used=0, precision=self.limits.max_precision)
  }
  out.write_zeros(max(0, self.limits.min_bits - used))
}

///|
/// Decodes `values` as integers.
pub fn[L : Lane] BlockCodec::decode_integers(
  self : BlockCodec[L],
  input : @bitstream.BitReader,
) -> Unit {
  let used = if self.limits.lossless() {
    self.decode_lossless(input, used=0)
  } else {
    self.decode_lossy(input, used=0, precision=self.limits.max_precision)
  }
  input.skip(max(0, self.limits.min_bits - used))
  self.work.blit_to(self.values, len=self.size)
}

///|
/// Number of bit planes worth keeping when the largest magnitude of the block has
/// the given exponent code. The transform can amplify errors by two bits per
/// dimension, plus two more for rounding.
fn[L : Lane] BlockCodec::planes_above_tolerance(
  self : BlockCodec[L],
  code : Int32,
) -> Int32 {
  let max_exponent = code - L::exponent_bias()
  let wanted = max_exponent - self.limits.min_exponent + 2 * self.rank + 2
  min(self.limits.max_precision, max(0, wanted))
}

///|
/// Encodes `values` as bit patterns of floating-point numbers.
pub fn[L : Lane] BlockCodec::encode_reals(
  self : BlockCodec[L],
  out : @bitstream.BitWriter,
) -> Unit raise NonFinite {
  let mut largest = L::zero()
  for x in self.values {
    let magnitude = x.magnitude()
    if magnitude > largest {
      largest = magnitude
    }
  }
  let finite = largest < L::infinity()
  // Exponent code of the block: 0 when all values are zero, otherwise bias + e
  // with 2^(e-1) <= largest < 2^e. Subnormals share the least code, 1.
  let mantissa_bits = L::width() - 1 - L::exponent_bits()
  let code = if largest == L::zero() {
    0
  } else {
    (largest >> mantissa_bits).low_word().reinterpret_as_int() + 1
  }
  let used = if self.limits.lossless() {
    self.encode_reals_lossless(out, code~, finite~)
  } else {
    guard finite else { raise NonFinite }
    self.encode_reals_lossy(out, code~)
  }
  out.write_zeros(max(0, self.limits.min_bits - used))
}

///|
fn[L : Lane] BlockCodec::encode_reals_lossy(
  self : BlockCodec[L],
  out : @bitstream.BitWriter,
  code~ : Int32,
) -> Int32 {
  let precision = self.planes_above_tolerance(code)
  if code == 0 || precision == 0 {
    out.write_bits(0, 1)
    return 1
  }
  out.write_bits(1, 1)
  out.write_bits(code.reinterpret_as_uint(), L::exponent_bits())
  L::quantize(from=self.values, to=self.work, code~)
  self.encode_lossy(out, used=1 + L::exponent_bits(), precision~)
}

///|
fn[L : Lane] BlockCodec::encode_reals_lossless(
  self : BlockCodec[L],
  out : @bitstream.BitWriter,
  code~ : Int32,
  finite~ : Bool,
) -> Int32 {
  if finite && self.quantizes_exactly(code) {
    if code == 0 {
      out.write_bits(0, 1)
      return 1
    }
    out.write_bits(1, 2)
    out.write_bits(code.reinterpret_as_uint(), L::exponent_bits())
    self.encode_lossless(out, used=2 + L::exponent_bits())
  } else {
    // a common exponent would lose bits; encode the bit patterns themselves,
    // converted from sign-magnitude to two's complement
    out.write_bits(3, 2)
    for i in 0..<self.size {
      self.work[i] = flip_negative(self.values[i])
    }
    self.encode_lossless(out, used=2)
  }
}

///|
/// Quantizes `values` into `work` and reports whether the decoder will recover `values` bit for
/// bit.
fn[L : Lane] BlockCodec::quantizes_exactly(
  self : BlockCodec[L],
  code : Int32,
) -> Bool {
  if code == 0 {
    // only negative zeros can differ from what the decoder produces
    return self.values.all(x => x == L::zero())
  }
  // The reference computes the scale factor 2^(width-2-e) in the scalar type
  // itself. If that overflows it falls back to encoding bit patterns.
  if L::width() - 2 - (code - L::exponent_bias()) > L::exponent_bias() {
    return false
  }
  L::quantize(from=self.values, to=self.work, code~)
  L::dequantize(from=self.work, to=self.check, code~)
  for i in 0..<self.size {
    if self.check[i] != self.values[i] {
      return false
    }
  }
  true
}

///|
/// Decodes `values` as bit patterns of floating-point numbers.
pub fn[L : Lane] BlockCodec::decode_reals(
  self : BlockCodec[L],
  input : @bitstream.BitReader,
) -> Unit {
  let lossless = self.limits.lossless()
  let used = if input.read_bits(1) == 0 {
    self.values.fill(L::zero())
    1
  } else if lossless && input.read_bits(1) == 1 {
    let used = self.decode_lossless(input, used=2)
    for i in 0..<self.size {
      self.values[i] = flip_negative(self.work[i])
    }
    used
  } else {
    let code = input.read_bits(L::exponent_bits()).reinterpret_as_int()
    let used = if lossless {
      self.decode_lossless(input, used=2 + L::exponent_bits())
    } else {
      let precision = self.planes_above_tolerance(code)
      self.decode_lossy(input, used=1 + L::exponent_bits(), precision~)
    }
    L::dequantize(from=self.work, to=self.values, code~)
    used
  }
  input.skip(max(0, self.limits.min_bits - used))
}

///|
/// Converts between sign-magnitude and two's complement (without the usual
/// increment, so that it is its own inverse).
fn[L : Lane] flip_negative(x : L) -> L {
  if x < L::zero() {
    x ^ L::magnitude(L::zero() - L::from_words(1, 0))
  } else {
    x
  }
}

///|
/// Transforms and encodes `work`. `used` bits of the block are already written;
/// returns the total.
fn[L : Lane] BlockCodec::encode_lossy(
  self : BlockCodec[L],
  out : @bitstream.BitWriter,
  used~ : Int32,
  precision~ : Int32,
) -> Int32 {
  for_each_line(self.work, rank=self.rank, inverse=false, forward_lift)
  ignore(self.to_halves())
  self.encode_planes(out, used~, precision~)
}

///|
fn[L : Lane] BlockCodec::decode_lossy(
  self : BlockCodec[L],
  input : @bitstream.BitReader,
  used~ : Int32,
  precision~ : Int32,
) -> Int32 {
  let used = self.decode_planes(input, used~, precision~)
  for_each_line(self.work, rank=self.rank, inverse=true, inverse_lift)
  used
}

///|
fn[L : Lane] BlockCodec::encode_lossless(
  self : BlockCodec[L],
  out : @bitstream.BitWriter,
  used~ : Int32,
) -> Int32 {
  for_each_line(self.work, rank=self.rank, inverse=false, forward_difference)
  // trailing planes that are zero everywhere need not be stored
  let precision = L::width() - self.to_halves()
  let precision = max(1, min(precision, self.limits.max_precision))
  let header = L::precision_bits()
  out.write_bits((precision - 1).reinterpret_as_uint(), header)
  self.encode_planes(out, used=used + header, precision~)
}

///|
fn[L : Lane] BlockCodec::decode_lossless(
  self : BlockCodec[L],
  input : @bitstream.BitReader,
  used~ : Int32,
) -> Int32 {
  let header = L::precision_bits()
  let precision = input.read_bits(header).reinterpret_as_int() + 1
  let used = self.decode_planes(input, used=used + header, precision~)
  for_each_line(self.work, rank=self.rank, inverse=true, inverse_difference)
  used
}

///|
/// Moves `work` to `low` and `high`, in coefficient order and in base minus two,
/// which unlike two's complement has leading zeros for small negative numbers too.
/// Returns the number of the lowest bit that is set in any coefficient.
fn[L : Lane] BlockCodec::to_halves(self : BlockCodec[L]) -> Int32 {
  let mask = L::negabinary_mask()
  let mut low_union = 0U
  let mut high_union = 0U
  for i in 0..<self.size {
    let x = (self.work[self.order[i].to_int()] + mask) ^ mask
    let low = x.low_word()
    let high = x.high_word()
    self.low[i] = low
    self.high[i] = high
    low_union = low_union | low
    high_union = high_union | high
  }
  if low_union != 0 {
    low_union.ctz()
  } else if high_union != 0 {
    32 + high_union.ctz()
  } else {
    L::width()
  }
}

///|
fn[L : Lane] BlockCodec::encode_planes(
  self : BlockCodec[L],
  out : @bitstream.BitWriter,
  used~ : Int32,
  precision~ : Int32,
) -> Int32 {
  let lowest = max(0, L::width() - precision)
  let budget = self.limits.budget(used)
  let planes = self.planes
  planes.start(budget~)
  if L::width() > 32 {
    let lowest = max(0, lowest - 32)
    planes.store(self.high, 0xffffffffU << lowest)
    planes.encode(out, lowest~)
  }
  if lowest < 32 && planes.left > 0 {
    planes.store(self.low, 0xffffffffU << lowest)
    planes.encode(out, lowest~)
  }
  used + budget - planes.left
}

///|
fn[L : Lane] BlockCodec::decode_planes(
  self : BlockCodec[L],
  input : @bitstream.BitReader,
  used~ : Int32,
  precision~ : Int32,
) -> Int32 {
  let lowest = max(0, L::width() - precision)
  let budget = self.limits.budget(used)
  let planes = self.planes
  planes.start(budget~)
  if L::width() > 32 {
    planes.decode(input, lowest=max(0, lowest - 32))
    planes.load(self.high)
  }
  if lowest < 32 && planes.left > 0 {
    planes.decode(input, lowest~)
    planes.load(self.low)
  } else {
    self.low.fill(0)
  }
  let mask = L::negabinary_mask()
  for i in 0..<self.size {
    let x = L::from_words(self.low[i], self.high[i])
    self.work[self.order[i].to_int()] = (x ^ mask) - mask
  }
  used + budget - planes.left
}
