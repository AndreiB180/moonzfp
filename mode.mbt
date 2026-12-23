///|
/// What to optimize for when compressing.
#derive(Eq, Debug)
pub(all) enum Mode {
  /// Spend exactly this many bits per value (amortized over each block). The size
  /// is known in advance; the error is not bounded.
  FixedRate(Double)
  /// Keep this many bit planes of each block, 1 to 64. Roughly bounds the relative
  /// error.
  FixedPrecision(Int32)
  /// Bound the absolute error of every value. The bound actually used is the
  /// largest power of two that is not above the given one. Floating-point only.
  FixedAccuracy(Double)
  /// Recover every bit, including those of NaNs and negative zeros.
  Reversible
  /// Set the limits of the block codec directly.
  Expert(@block.Limits)
}

///|
/// Largest block of any type in any standard mode, in bits.
const MAX_BLOCK_BITS : Int32 = 16658

///|
/// The parameter fields of the header cannot express larger blocks.
const MAX_HEADER_BLOCK_BITS : Int32 = 32768

///|
fn limits(
  min_bits~ : Int32 = 1,
  max_bits~ : Int32 = MAX_BLOCK_BITS,
  max_precision~ : Int32 = 64,
  min_exponent~ : Int32 = @block.LEAST_EXPONENT,
) -> @block.Limits {
  { min_bits, max_bits, max_precision, min_exponent, }
}

///|
/// Limits of the block codec that implement this mode.
pub fn Mode::limits(
  self : Mode,
  scalar : ScalarType,
  rank : Int32,
) -> @block.Limits raise ZfpError {
  match self {
    FixedRate(rate) => {
      guard rate > 0.0 && rate * 256.0 <= MAX_HEADER_BLOCK_BITS.to_double() else {
        raise InvalidMode("rate must be positive and at most 128")
      }
      let values = (1 << (2 * rank)).to_double()
      let bits = (values * rate + 0.5).floor().to_int()
      let bits = bits.max(prefix_bits(scalar, lossless=false))
      limits(min_bits=bits, max_bits=bits)
    }
    FixedPrecision(precision) => {
      guard precision is (1..<=64) else {
        raise InvalidMode("precision must be between 1 and 64")
      }
      limits(max_precision=precision)
    }
    FixedAccuracy(tolerance) => {
      guard scalar is (Float32 | Float64) else {
        raise InvalidMode("FixedAccuracy applies to floating-point arrays only")
      }
      guard tolerance >= 0.0 && tolerance.is_finite() else {
        raise InvalidMode("tolerance must be finite and not negative")
      }
      limits(min_exponent=floor_log2(tolerance))
    }
    Reversible => limits(min_exponent=@block.LEAST_EXPONENT - 1)
    Expert(limits) => {
      guard limits.min_bits >= 0 &&
        limits.max_bits >= 1 &&
        limits.min_bits <= limits.max_bits else {
        raise InvalidMode("block size limits are out of order")
      }
      guard limits.max_precision is (1..<=64) else {
        raise InvalidMode("precision must be between 1 and 64")
      }
      guard limits.max_bits >= prefix_bits(scalar, lossless=limits.lossless()) else {
        raise InvalidMode("max_bits leaves no room for the exponent of a block")
      }
      limits
    }
  }
}

///|
/// Most bits that a block spends on flags, exponent and precision before its first
/// bit plane, but at least 1.
fn prefix_bits(scalar : ScalarType, lossless~ : Bool) -> Int32 {
  match (scalar, lossless) {
    (Int32 | Int64, false) => 1
    (Int32, true) => 5
    (Int64, true) => 6
    (Float32, false) => 1 + 8
    (Float64, false) => 1 + 11
    (Float32, true) => 2 + 8 + 5
    (Float64, true) => 2 + 11 + 6
  }
}

///|
/// Exponent of the largest power of two not above `x`, or the least exponent if
/// `x` is zero.
fn floor_log2(x : Double) -> Int32 {
  let bits = x.reinterpret_as_uint64()
  let exponent = (bits >> 52).to_int()
  if bits == 0 {
    @block.LEAST_EXPONENT
  } else if exponent == 0 {
    @block.LEAST_EXPONENT + 63 - bits.clz()
  } else {
    exponent - 1023
  }
}
