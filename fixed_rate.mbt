///|
/// The place of one element. Like in `Shape`, x comes first and varies fastest.
#derive(Eq, Debug)
pub(all) enum Position {
  P1(Int32)
  P2(Int32, Int32)
  P3(Int32, Int32, Int32)
  P4(Int32, Int32, Int32, Int32)
}

///|
fn Position::rank(self : Position) -> Int32 {
  match self {
    P1(_) => 1
    P2(_, _) => 2
    P3(_, _, _) => 3
    P4(_, _, _, _) => 4
  }
}

///|
/// The coordinates in all four dimensions, 0 for those that are absent.
fn Position::coordinates(self : Position) -> (Int32, Int32, Int32, Int32) {
  match self {
    P1(x) => (x, 0, 0, 0)
    P2(x, y) => (x, y, 0, 0)
    P3(x, y, z) => (x, y, z, 0)
    P4(x, y, z, w) => (x, y, z, w)
  }
}

///|
/// Reads parts of an array that was compressed with `FixedRate`, without
/// decompressing the rest. All blocks of such an array have the same size, so the
/// place of each is known.
///
/// A reader only exists for data that permits this: opening checks the mode and
/// that the last block is there. After that nothing but a position outside of the
/// array can go wrong.
///
/// ```mbt check
/// test {
///   let table = Array::makei(1000 * 1000, i => (i % 1000 * (i / 1000)).to_double())
///   let bytes = @zfp.compress(table[:], D2(1000, 1000), FixedRate(16))
///   let reader : @zfp.FixedRateReader[Double] = @zfp.FixedRateReader::open(bytes)
///   assert_true((reader.get(P2(30, 20)) - 600).abs() < 1)
///   let part = reader.read(P2(500, 700), D2(10, 3))
///   assert_eq(part.length(), 30)
///   assert_true((part[1 + 10 * 2] - 501 * 702).abs() < 1)
/// }
/// ```
struct FixedRateReader[S] {
  bytes : BytesView
  shape : Shape
  limits : @block.Limits
  // position of the first block, in bits
  start : Int64
  // the block that `get` has decoded last
  cache : FixedArray[S]
  mut cached : Int64
}

///|
/// Opens an array written by `compress` or by any zfp program that includes the
/// full header.
pub fn[S : Scalar] FixedRateReader::open(
  bytes : BytesView,
) -> FixedRateReader[S] raise ZfpError {
  let input = @bitstream.BitReader(bytes)
  let header = Header::read(input)
  let expected = S::scalar_type()
  guard header.scalar == expected else {
    raise TypeMismatch(expected~, actual=header.scalar)
  }
  FixedRateReader::new(
    bytes,
    header.shape,
    header.limits,
    start=input.position(),
  )
}

///|
/// Opens an array written by `encode` with this shape and `FixedRate(rate)`.
pub fn[S : Scalar] FixedRateReader::open_plain(
  bytes : BytesView,
  shape : Shape,
  rate~ : Double,
) -> FixedRateReader[S] raise ZfpError {
  shape.validate()
  let limits = FixedRate(rate).limits(S::scalar_type(), shape.rank())
  FixedRateReader::new(bytes, shape, limits, start=0)
}

///|
fn[S : Scalar] FixedRateReader::new(
  bytes : BytesView,
  shape : Shape,
  limits : @block.Limits,
  start~ : Int64,
) -> FixedRateReader[S] raise ZfpError {
  // Lossless blocks vary in size even if the limits agree, because the reference
  // does not pad those that are zero. The same holds for a size without room for
  // the exponent, which does not limit anything.
  guard limits.min_bits == limits.max_bits &&
    !limits.lossless() &&
    limits.max_bits >= prefix_bits(S::scalar_type(), lossless=false) else {
    raise NotFixedRate
  }
  let end = start + shape.blocks() * limits.max_bits.to_int64()
  guard end <= bytes.length().to_int64() * 8 else { raise Truncated }
  {
    bytes,
    shape,
    limits,
    start,
    cache: FixedArray::make(1 << (2 * shape.rank()), S::zero()),
    cached: -1,
  }
}

///|
pub fn[S] FixedRateReader::shape(self : FixedRateReader[S]) -> Shape {
  self.shape
}

///|
/// One element. The block around it is kept, so visiting neighbours is cheap.
pub fn[S : Scalar] FixedRateReader::get(
  self : FixedRateReader[S],
  at : Position,
) -> S raise ZfpError {
  let (nx, ny, nz, nw) = self.shape.extents()
  let (x, y, z, w) = at.coordinates()
  guard at.rank() == self.shape.rank() &&
    x >= 0 &&
    x < nx &&
    y >= 0 &&
    y < ny &&
    z >= 0 &&
    z < nz &&
    w >= 0 &&
    w < nw else {
    raise OutsideShape(at, self.shape)
  }
  let block = block_index(self.shape, x, y, z, w)
  // the cached block has the extents that fit into the array
  let first = (x & -4, y & -4, z & -4, w & -4)
  let extents = (
    (nx - first.0).min(4),
    (ny - first.1).min(4),
    (nz - first.2).min(4),
    (nw - first.3).min(4),
  )
  if block != self.cached {
    self.fill(first, extents, self.cache.mut_view())
    self.cached = block
  }
  self.cache[(x & 3) +
  extents.0 * ((y & 3) + extents.1 * ((z & 3) + extents.2 * (w & 3)))]
}

///|
/// The elements of the box that starts at `from` and has the shape `size`, x
/// varying fastest. Decodes only the blocks that the box touches.
pub fn[S : Scalar] FixedRateReader::read(
  self : FixedRateReader[S],
  from : Position,
  size : Shape,
) -> FixedArray[S] raise ZfpError {
  size.validate()
  let (nx, ny, nz, nw) = self.shape.extents()
  let (x, y, z, w) = from.coordinates()
  let extents = size.extents()
  fn fits(start : Int32, length : Int32, limit : Int32) {
    // written such that nothing can overflow
    start >= 0 && length <= limit && start <= limit - length
  }

  guard from.rank() == self.shape.rank() &&
    size.rank() == self.shape.rank() &&
    fits(x, extents.0, nx) &&
    fits(y, extents.1, ny) &&
    fits(z, extents.2, nz) &&
    fits(w, extents.3, nw) else {
    raise OutsideShape(from, self.shape)
  }
  guard size.elements() <= 0x7fffffff else { raise InvalidShape(size) }
  let out = FixedArray::make(size.elements().to_int(), S::zero())
  self.fill((x, y, z, w), extents, out.mut_view())
  out
}

///|
fn[S : Scalar] FixedRateReader::fill(
  self : FixedRateReader[S],
  from : (Int32, Int32, Int32, Int32),
  extents : (Int32, Int32, Int32, Int32),
  out : MutArrayView[S],
) -> Unit {
  let part = {
    shape: self.shape,
    from,
    extents,
    start: self.start,
    limits: self.limits,
  }
  S::decode_part(out, part, @bitstream.BitReader(self.bytes))
}

///|
/// Number of the block that holds an element, in the order of the stream.
fn block_index(
  shape : Shape,
  x : Int32,
  y : Int32,
  z : Int32,
  w : Int32,
) -> Int64 {
  fn blocks(n : Int32) {
    ((n - 1) / 4 + 1).to_int64()
  }

  let (nx, ny, nz, _) = shape.extents()
  (x / 4).to_int64() +
  blocks(nx) *
  (
    (y / 4).to_int64() +
    blocks(ny) * ((z / 4).to_int64() + blocks(nz) * (w / 4).to_int64())
  )
}

///|
/// A box inside of an array with blocks of equal size. Created by
/// `FixedRateReader` only, which has checked that the box is inside.
struct Part {
  shape : Shape
  from : (Int32, Int32, Int32, Int32)
  extents : (Int32, Int32, Int32, Int32)
  // position of the first block of the array, in bits
  start : Int64
  limits : @block.Limits
}

///|
/// Decodes the blocks that a box touches and copies what is inside.
fn[S, L : @block.Lane] decode_box(
  out : MutArrayView[S],
  part : Part,
  input : @bitstream.BitReader,
  from_lane : (L) -> S,
  decode : (@block.BlockCodec[L]) -> Unit,
) -> Unit {
  let codec = @block.BlockCodec(rank=part.shape.rank(), limits=part.limits)
  let (x0, y0, z0, w0) = part.from
  let (nx, ny, nz, nw) = part.extents
  for w = w0 & -4; w < w0 + nw; w = w + 4 {
    for z = z0 & -4; z < z0 + nz; z = z + 4 {
      for y = y0 & -4; y < y0 + ny; y = y + 4 {
        for x = x0 & -4; x < x0 + nx; x = x + 4 {
          let index = block_index(part.shape, x, y, z, w)
          input.seek(part.start + index * part.limits.max_bits.to_int64())
          decode(codec)
          for l in w.max(w0)..<(w + 4).min(w0 + nw) {
            for k in z.max(z0)..<(z + 4).min(z0 + nz) {
              for j in y.max(y0)..<(y + 4).min(y0 + ny) {
                let to = nx * (j - y0 + ny * (k - z0 + nz * (l - w0))) - x0
                let from = 4 * (j - y + 4 * (k - z + 4 * (l - w))) - x
                for i in x.max(x0)..<(x + 4).min(x0 + nx) {
                  out[to + i] = from_lane(codec.values[from + i])
                }
              }
            }
          }
        }
      }
    }
  }
}
