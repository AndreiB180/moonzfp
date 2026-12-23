///|
/// A lane is the two's complement integer in which one array element travels
/// through the codec: `Int` for 32-bit elements and `Int64` for 64-bit ones.
///
/// zfp supports four scalar types, but only two arithmetics. A lane is also able
/// to view its own bits as the IEEE number of the same width, so floating-point
/// blocks need no second type parameter: they are integer blocks whose lanes are
/// bit patterns until `quantize` turns them into numbers.
///
/// All arithmetic wraps around, as MoonBit integers do on every backend.
pub trait Lane: Add + Sub + Shl + Shr + BitAnd + BitOr + BitXOr + Compare {
  /// Number of bits, a power of two.
  fn width() -> Int32
  /// Number of bits that hold any value of `precision - 1`.
  fn precision_bits() -> Int32 = _
  fn zero() -> Self
  /// `0b…1010`, the constant that maps two's complement to base minus two.
  fn negabinary_mask() -> Self
  fn low_word(Self) -> UInt32
  /// Bits 32 and up; zero for 32-bit lanes.
  fn high_word(Self) -> UInt32
  fn from_words(UInt32, UInt32) -> Self

  // ---- the lane seen as the bit pattern of an IEEE number ----

  /// Number of exponent bits.
  fn exponent_bits() -> Int32
  /// Everything but the sign bit. Magnitudes are ordered like the numbers they
  /// represent, and NaN is above infinity.
  fn magnitude(Self) -> Self
  /// Bit pattern of positive infinity.
  fn infinity() -> Self
  /// Bias of the exponent field.
  fn exponent_bias() -> Int32 = _
  /// Turns bit patterns `x` into integers `trunc(x * 2^(width - 2 - emax))`, where
  /// `emax = code - bias`. All `x` satisfy `abs(x) < 2^emax`. The arrays have the
  /// same length and may be the same.
  fn quantize(from~ : FixedArray[Self], to~ : FixedArray[Self], code~ : Int32) -> Unit
  /// Undoes `quantize`, rounding exactly as the reference decoder does.
  fn dequantize(from~ : FixedArray[Self], to~ : FixedArray[Self], code~ : Int32) -> Unit
}

///|
impl Lane with fn precision_bits() {
  Self::width().ctz()
}

///|
impl Lane with fn exponent_bias() {
  (1 << (Self::exponent_bits() - 1)) - 1
}

///|
/// `2^k` for `-1022 <= k <= 1023`, built from its bit pattern.
fn power_of_two(k : Int32) -> Double {
  ((k + 1023).to_int64() << 52).reinterpret_as_double()
}

///|
pub impl Lane for Int32 with fn width() {
  32
}

///|
pub impl Lane for Int32 with fn zero() {
  0
}

///|
pub impl Lane for Int32 with fn negabinary_mask() {
  0xaaaaaaaaU.reinterpret_as_int()
}

///|
pub impl Lane for Int32 with fn low_word(self) {
  self.reinterpret_as_uint()
}

///|
pub impl Lane for Int32 with fn high_word(_) {
  0
}

///|
pub impl Lane for Int32 with fn from_words(low, _) {
  low.reinterpret_as_int()
}

///|
pub impl Lane for Int32 with fn exponent_bits() {
  8
}

///|
pub impl Lane for Int32 with fn magnitude(self) {
  self & 0x7fffffff
}

///|
pub impl Lane for Int32 with fn infinity() {
  0x7f800000
}

///|
pub impl Lane for Int32 with fn quantize(from~, to~, code~) {
  // double precision holds every scale factor and every product exactly
  let scale = power_of_two(30 - (code - 127))
  for i in 0..<from.length() {
    let x = Float::reinterpret_from_int(from[i]).to_double()
    to[i] = (x * scale).to_int()
  }
}

///|
pub impl Lane for Int32 with fn dequantize(from~, to~, code~) {
  // The reference rounds the integer to single precision before scaling, and its
  // scale factor may be subnormal or vanish. Both affect the last bit.
  let scale = Float::from_double(power_of_two(code - 127 - 30))
  for i in 0..<from.length() {
    to[i] = (Float::from_int(from[i]) * scale).reinterpret_as_int()
  }
}

///|
pub impl Lane for Int64 with fn width() {
  64
}

///|
pub impl Lane for Int64 with fn zero() {
  0L
}

///|
pub impl Lane for Int64 with fn negabinary_mask() {
  0xaaaaaaaaaaaaaaaaUL.reinterpret_as_int64()
}

///|
pub impl Lane for Int64 with fn low_word(self) {
  self.to_uint()
}

///|
pub impl Lane for Int64 with fn high_word(self) {
  (self >> 32).to_uint()
}

///|
pub impl Lane for Int64 with fn from_words(low, high) {
  (low.to_uint64() | (high.to_uint64() << 32)).reinterpret_as_int64()
}

///|
pub impl Lane for Int64 with fn exponent_bits() {
  11
}

///|
pub impl Lane for Int64 with fn magnitude(self) {
  self & 0x7fffffffffffffffL
}

///|
pub impl Lane for Int64 with fn infinity() {
  0x7ff0000000000000L
}

///|
pub impl Lane for Int64 with fn quantize(from~, to~, code~) {
  // the scale factor of tiny blocks exceeds the double range; applying it in two
  // exact steps avoids the overflow
  let exponent = 62 - (code - 1023)
  let lift = if exponent > 1023 { 512 } else { 0 }
  let scale = power_of_two(exponent - lift)
  let extra = power_of_two(lift)
  for i in 0..<from.length() {
    to[i] = (from[i].reinterpret_as_double() * extra * scale).to_int64()
  }
}

///|
pub impl Lane for Int64 with fn dequantize(from~, to~, code~) {
  let exponent = code - 1023 - 62
  // subnormal or zero below 2^-1022, as with `ldexp`
  let scale = if exponent >= -1022 {
    power_of_two(exponent)
  } else {
    power_of_two(exponent + 512) * power_of_two(-512)
  }
  for i in 0..<from.length() {
    to[i] = (from[i].to_double() * scale).reinterpret_as_int64()
  }
}
