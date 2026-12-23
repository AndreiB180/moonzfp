///|
/// What the header of a compressed array says about it.
#derive(Eq, Debug)
pub struct Header {
  scalar : ScalarType
  shape : Shape
  limits : @block.Limits
}

///|
/// Version of the compressed format that this library reads and writes.
pub const CODEC_VERSION : Int32 = 5

///|
/// Mode numbers below this one fit in 12 bits; it doubles as the escape prefix of
/// the long form.
const LONG_MODE : UInt64 = 0xfff

///|
fn ScalarType::code(self : ScalarType) -> UInt64 {
  match self {
    Int32 => 0
    Int64 => 1
    Float32 => 2
    Float64 => 3
  }
}

///|
/// Bits each extent occupies in the header.
fn extent_bits(rank : Int32) -> Int32 {
  48 / rank
}

///|
/// The header is 32 bits of magic, 52 bits of type and shape, and 12 or 64 bits of
/// compression parameters.
fn Header::write(self : Header, out : @bitstream.BitWriter) -> Unit {
  for c in [b'z', b'f', b'p', CODEC_VERSION.to_byte()] {
    out.write_bits(c.to_uint(), 8)
  }
  let rank = self.shape.rank()
  out.write_bits64(self.scalar.code(), 2)
  out.write_bits((rank - 1).reinterpret_as_uint(), 2)
  let (x, y, z, w) = self.shape.extents()
  for axis, n in [x, y, z, w] {
    if axis < rank {
      out.write_bits64((n - 1).to_uint64(), extent_bits(rank))
    }
  }
  let mode = limits_to_code(self.limits)
  out.write_bits64(mode, if mode < LONG_MODE { 12 } else { 64 })
}

///|
fn Header::read(input : @bitstream.BitReader) -> Header raise ZfpError {
  for c in [b'z', b'f', b'p', CODEC_VERSION.to_byte()] {
    guard input.read_bits(8) == c.to_uint() else { raise BadHeader }
  }
  let scalar = match input.read_bits(2) {
    0 => Int32
    1 => Int64
    2 => Float32
    _ => Float64
  }
  let rank = input.read_bits(2).reinterpret_as_int() + 1
  fn extent() raise ZfpError {
    let n = input.read_bits64(extent_bits(rank)) + 1
    // arrays are indexed by Int
    guard n <= 0x7fffffff else { raise BadHeader }
    n.to_int()
  }

  let shape = match rank {
    1 => D1(extent())
    2 => {
      let x = extent()
      D2(x, extent())
    }
    3 => {
      let x = extent()
      let y = extent()
      D3(x, y, extent())
    }
    _ => {
      let x = extent()
      let y = extent()
      let z = extent()
      D4(x, y, z, extent())
    }
  }
  let mode = input.read_bits64(12)
  let mode = if mode < LONG_MODE {
    mode
  } else {
    mode | (input.read_bits64(52) << 12)
  }
  guard !input.overrun() else { raise BadHeader }
  let limits = code_to_limits(mode)
  guard limits.min_bits <= limits.max_bits && limits.max_precision <= 64 else {
    raise BadHeader
  }
  { scalar, shape, limits, }
}

///|
/// Packs the limits into 12 bits if they belong to one of the standard modes, and
/// into 64 bits otherwise.
fn limits_to_code(l : @block.Limits) -> UInt64 {
  let any_size = l.min_bits <= 1 && l.max_bits >= MAX_BLOCK_BITS
  let any_precision = l.max_precision == 64
  let any_exponent = l.min_exponent == @block.LEAST_EXPONENT
  let short = if any_size && any_precision && any_exponent {
    // the default limits count as an expert setting
    None
  } else if l.min_bits == l.max_bits &&
    l.max_bits <= 2048 &&
    any_precision &&
    any_exponent {
    Some(l.max_bits - 1)
  } else if any_size && any_exponent {
    Some(2048 + l.max_precision - 1)
  } else if any_size && any_precision && l.lossless() {
    Some(2176)
  } else if any_size && any_precision && l.min_exponent <= 843 {
    Some(2177 + l.min_exponent - @block.LEAST_EXPONENT)
  } else {
    None
  }
  match short {
    Some(code) => code.to_uint64()
    None => {
      fn field(value : Int32, limit : Int32) {
        (value.clamp(min=1, max=limit) - 1).to_uint64()
      }

      let exponent = (l.min_exponent + 16495)
        .clamp(min=0, max=0x7fff)
        .to_uint64()
      LONG_MODE |
      (field(l.min_bits, 0x8000) << 12) |
      (field(l.max_bits, 0x8000) << 27) |
      (field(l.max_precision, 0x80) << 42) |
      (exponent << 49)
    }
  }
}

///|
/// Inverse of `limits_to_code`.
fn code_to_limits(code : UInt64) -> @block.Limits {
  if code < LONG_MODE {
    let code = code.to_int()
    if code < 2048 {
      limits(min_bits=code + 1, max_bits=code + 1)
    } else if code < 2176 {
      limits(max_precision=code - 2048 + 1)
    } else if code == 2176 {
      limits(min_exponent=@block.LEAST_EXPONENT - 1)
    } else {
      limits(min_exponent=code - 2177 + @block.LEAST_EXPONENT)
    }
  } else {
    fn field(shift : Int32, bits : Int32) {
      ((code >> shift) & ((1UL << bits) - 1)).to_int()
    }

    {
      min_bits: field(12, 15) + 1,
      max_bits: field(27, 15) + 1,
      max_precision: field(42, 7) + 1,
      min_exponent: field(49, 15) - 16495,
    }
  }
}
