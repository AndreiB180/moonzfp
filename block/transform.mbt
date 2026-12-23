///|
/// Applies `lift` to every line of a `4^rank` block along each axis. The axes run
/// from the fastest varying one up, or down when `inverse` is set.
fn[L] for_each_line(
  values : FixedArray[L],
  rank~ : Int32,
  inverse~ : Bool,
  lift : (FixedArray[L], Int32, Int32) -> Unit,
) -> Unit {
  let size = 1 << (2 * rank)
  for step in 0..<rank {
    let axis = if inverse { rank - 1 - step } else { step }
    let stride = 1 << (2 * axis)
    for outer = 0; outer < size; outer = outer + 4 * stride {
      for start in outer..<(outer + stride) {
        lift(values, start, stride)
      }
    }
  }
}

///|
/// Forward decorrelating transform of one line; an approximately orthogonal
/// transform close to the discrete cosine transform.
///
/// ```text
///        ( 4  4  4  4) (x)
/// 1/16 * ( 5  1 -1 -5) (y)
///        (-4  4  4 -4) (z)
///        (-2  6 -6  2) (w)
/// ```
fn[L : Lane] forward_lift(p : FixedArray[L], start : Int32, s : Int32) -> Unit {
  let mut x = p[start]
  let mut y = p[start + s]
  let mut z = p[start + 2 * s]
  let mut w = p[start + 3 * s]
  x = (x + w) >> 1
  w = w - x
  z = (z + y) >> 1
  y = y - z
  x = (x + z) >> 1
  z = z - x
  w = (w + y) >> 1
  y = y - w
  w = w + (y >> 1)
  y = y - (w >> 1)
  p[start] = x
  p[start + s] = y
  p[start + 2 * s] = z
  p[start + 3 * s] = w
}

///|
/// Inverse of `forward_lift` up to the bits its shifts discard.
fn[L : Lane] inverse_lift(p : FixedArray[L], start : Int32, s : Int32) -> Unit {
  let mut x = p[start]
  let mut y = p[start + s]
  let mut z = p[start + 2 * s]
  let mut w = p[start + 3 * s]
  y = y + (w >> 1)
  w = w - (y >> 1)
  y = y + w
  w = (w << 1) - y
  z = z + x
  x = (x << 1) - z
  y = y + z
  z = (z << 1) - y
  w = w + x
  x = (x << 1) - w
  p[start] = x
  p[start + s] = y
  p[start + 2 * s] = z
  p[start + 3 * s] = w
}

///|
/// Reversible forward transform: the coefficients of the interpolating cubic in
/// Newton form, that is, repeated differences (a high-order Lorenzo predictor).
fn[L : Lane] forward_difference(
  p : FixedArray[L],
  start : Int32,
  s : Int32,
) -> Unit {
  let x = p[start]
  let y = p[start + s]
  let z = p[start + 2 * s]
  let w = p[start + 3 * s]
  // first, second and third differences, computed from the far end
  let (w1, z1, y1) = (w - z, z - y, y - x)
  let (w2, z2) = (w1 - z1, z1 - y1)
  p[start + s] = y1
  p[start + 2 * s] = z2
  p[start + 3 * s] = w2 - z2
}

///|
/// Exact inverse of `forward_difference`.
fn[L : Lane] inverse_difference(
  p : FixedArray[L],
  start : Int32,
  s : Int32,
) -> Unit {
  let x = p[start]
  let y = p[start + s]
  let z = p[start + 2 * s]
  let w = p[start + 3 * s]
  let w2 = w + z
  let z1 = z + y
  let w1 = w2 + z1
  let y0 = y + x
  let z0 = z1 + y0
  p[start + s] = y0
  p[start + 2 * s] = z0
  p[start + 3 * s] = w1 + z0
}
