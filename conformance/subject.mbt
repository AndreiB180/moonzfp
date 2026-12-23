///|
/// An element type together with the test data that zfp prescribes for it.
priv trait Subject: @zfp.Scalar {
  /// The bit pattern, zero-extended.
  fn bits(Self) -> UInt64
  fn from_bits(UInt64) -> Self
  /// The first `n` values of the random sequence for block tests.
  fn random_values(Int32) -> FixedArray[Self]
  /// Parameters of the smooth test array: least size and amplitude in bits.
  fn smooth_parameters() -> (Int32, Int32)
  fn from_smooth(Int64) -> Self
  /// Bit patterns that need the lossless mode, in the order of the checksum table.
  fn special_values() -> FixedArray[UInt64]
}

///|
impl Subject for Int32 with fn bits(self) {
  self.reinterpret_as_uint().to_uint64()
}

///|
impl Subject for Int32 with fn from_bits(bits) {
  bits.to_int()
}

///|
impl Subject for Int32 with fn random_values(n) {
  let random = Random32()
  FixedArray::makei(n, _ => random.next().reinterpret_as_int() - 0x40000000)
}

///|
impl Subject for Int32 with fn smooth_parameters() {
  (4096, 30)
}

///|
impl Subject for Int32 with fn from_smooth(value) {
  value.to_int()
}

///|
impl Subject for Int32 with fn special_values() {
  []
}

///|
impl Subject for Int64 with fn bits(self) {
  self.reinterpret_as_uint64()
}

///|
impl Subject for Int64 with fn from_bits(bits) {
  bits.reinterpret_as_int64()
}

///|
impl Subject for Int64 with fn random_values(n) {
  let random = Random64()
  FixedArray::makei(n, _ => {
    random.next().reinterpret_as_int64() - 0x4000000000000000L
  })
}

///|
impl Subject for Int64 with fn smooth_parameters() {
  (4096, 62)
}

///|
impl Subject for Int64 with fn from_smooth(value) {
  value
}

///|
impl Subject for Int64 with fn special_values() {
  []
}

///|
impl Subject for Float with fn bits(self) {
  self.reinterpret_as_uint().to_uint64()
}

///|
impl Subject for Float with fn from_bits(bits) {
  Float::reinterpret_from_uint(bits.to_uint())
}

///|
impl Subject for Float with fn random_values(n) {
  let random = Random32()
  FixedArray::makei(n, _ => {
    let value = ((random.next() >> 7) & 0xffffff).reinterpret_as_int() -
      0x800000
    Float::from_int(value) / 4096
  })
}

///|
impl Subject for Float with fn smooth_parameters() {
  (1000000, 23)
}

///|
impl Subject for Float with fn from_smooth(value) {
  Float::from_int(value.to_int()) / 4096
}

///|
impl Subject for Float with fn special_values() {
  [
    0x00000000, 0x80000000, // zeros
     0x00000001, 0x80000001, // smallest subnormals
     0x7f7fffff, 0xff7fffff, // largest numbers
     0x7f800000, 0xff800000, // infinities
     0x7fc00000, // quiet NaN
     0x7fa00000, // signaling NaN
  ]
}

///|
impl Subject for Double with fn bits(self) {
  self.reinterpret_as_uint64()
}

///|
impl Subject for Double with fn from_bits(bits) {
  bits.reinterpret_as_double()
}

///|
impl Subject for Double with fn random_values(n) {
  let random = Random64()
  FixedArray::makei(n, _ => {
    let value = (random.next() >> 11) & 0x1fffffffffffffUL
    (value.reinterpret_as_int64() - 0x10000000000000L).to_double() / 67108864
  })
}

///|
impl Subject for Double with fn smooth_parameters() {
  (1000000, 52)
}

///|
impl Subject for Double with fn from_smooth(value) {
  value.to_double() / 67108864
}

///|
impl Subject for Double with fn special_values() {
  [
    0x0000000000000000, 0x8000000000000000, // zeros
     0x0000000000000001, 0x8000000000000001, // smallest subnormals
     0x7fefffffffffffff, 0xffefffffffffffff, // largest numbers
     0x7ff0000000000000, 0xfff0000000000000, // infinities
     0x7ff8000000000000, // quiet NaN
     0x7ff4000000000000, // signaling NaN
  ]
}
