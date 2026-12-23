///|
/// Signed fixed-point number with 64 integer and 32 fraction bits, in which the
/// test arrays of zfp are computed. Arithmetic wraps around; products are rounded
/// towards negative infinity.
priv struct Fixed {
  int : Int64
  frac : UInt32
}

///|
impl Add for Fixed with fn add(a, b) {
  let frac = a.frac.to_uint64() + b.frac.to_uint64()
  {
    int: a.int + b.int + (frac >> 32).to_int().to_int64(),
    frac: frac.to_uint(),
  }
}

///|
impl Sub for Fixed with fn sub(a, b) {
  let borrow = if a.frac < b.frac { 1L } else { 0L }
  { int: a.int - b.int - borrow, frac: a.frac - b.frac, }
}

///|
/// `a * frac * 2^-32`
fn scale_down(a : Int64, frac : UInt32) -> Fixed {
  let frac = frac.to_uint64()
  let low = a.reinterpret_as_uint64() & 0xffffffff
  let part = low * frac
  let high = (a >> 32) * frac.reinterpret_as_int64()
  { int: high + (part >> 32).reinterpret_as_int64(), frac: part.to_uint(), }
}

///|
impl Mul for Fixed with fn mul(a, b) {
  let tail = (a.frac.to_uint64() * b.frac.to_uint64()) >> 32
  let tail = { int: 0, frac: tail.to_uint(), }
  { int: a.int * b.int, frac: 0, } +
  scale_down(a.int, b.frac) +
  scale_down(b.int, a.frac) +
  tail
}

///|
/// Nearest integer; halves round up.
fn Fixed::round(self : Fixed) -> Int64 {
  self.int + (self.frac >> 31).reinterpret_as_int().to_int64()
}
