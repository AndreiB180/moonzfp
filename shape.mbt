///|
/// The extent of an array along each of its one to four dimensions. As everywhere
/// in this library the first index, x, varies fastest.
#derive(Eq, Debug)
pub(all) enum Shape {
  D1(Int32)
  D2(Int32, Int32)
  D3(Int32, Int32, Int32)
  D4(Int32, Int32, Int32, Int32)
}

///|
/// Number of dimensions.
pub fn Shape::rank(self : Shape) -> Int32 {
  match self {
    D1(_) => 1
    D2(_) => 2
    D3(_) => 3
    D4(_) => 4
  }
}

///|
/// The extents in all four dimensions, 1 for those that are absent.
fn Shape::extents(self : Shape) -> (Int32, Int32, Int32, Int32) {
  match self {
    D1(x) => (x, 1, 1, 1)
    D2(x, y) => (x, y, 1, 1)
    D3(x, y, z) => (x, y, z, 1)
    D4(x, y, z, w) => (x, y, z, w)
  }
}

///|
/// Number of elements. Large shapes read from a header can exceed `Int`.
pub fn Shape::elements(self : Shape) -> Int64 {
  let (x, y, z, w) = self.extents()
  x.to_int64() * y.to_int64() * z.to_int64() * w.to_int64()
}

///|
/// Number of blocks of side four, counting partial ones.
pub fn Shape::blocks(self : Shape) -> Int64 {
  fn blocks(n : Int32) {
    (n.to_int64() + 3) / 4
  }

  let (x, y, z, w) = self.extents()
  blocks(x) * blocks(y) * blocks(z) * blocks(w)
}

///|
/// Checks that all extents are positive and fit the bits that the header reserves
/// for them, which also keeps the element count below 2^48.
fn Shape::validate(self : Shape) -> Unit raise ZfpError {
  let limit = match self {
    D1(_) => 0x7fffffff
    D2(_) => 1 << 24
    D3(_) => 1 << 16
    D4(_) => 1 << 12
  }
  let (x, y, z, w) = self.extents()
  for n in [x, y, z, w] {
    guard n > 0 && n <= limit else { raise InvalidShape(self) }
  }
}

///|
/// Where the elements of an array live: element `(x, y, z, w)` is at index
/// `offset + x*sx + y*sy + z*sz + w*sw`. Only created by `Layout::new`, so a
/// layout never points outside of its array.
struct Layout {
  rank : Int32
  extents : (Int32, Int32, Int32, Int32)
  strides : (Int32, Int32, Int32, Int32)
  offset : Int32
}

///|
/// Validates a layout against the length of the array. Without strides the
/// elements are contiguous. Strides may be negative.
fn Layout::new(
  shape : Shape,
  strides : ArrayView[Int32]?,
  offset : Int32,
  length~ : Int32,
) -> Layout raise ZfpError {
  shape.validate()
  let rank = shape.rank()
  let (nx, ny, nz, nw) = shape.extents()
  let reach = shape.elements() + offset.to_int64()
  let strides = match strides {
    None => {
      guard offset >= 0 && reach <= length.to_int64() else {
        raise OutOfBounds(
          length~,
          index=if offset < 0 { offset.to_int64() } else { reach - 1 },
        )
      }
      // products fit because the array is that large
      (1, nx, nx * ny, nx * ny * nz)
    }
    Some(given) => {
      guard given.length() == rank else {
        raise InvalidStrides(expected=rank, actual=given.length())
      }
      let mut low = offset.to_int64()
      let mut high = low
      let extents = [nx, ny, nz, nw]
      for axis, stride in given {
        let span = stride.to_int64() * (extents[axis] - 1).to_int64()
        if span < 0 {
          low += span
        } else {
          high += span
        }
      }
      guard low >= 0 else { raise OutOfBounds(length~, index=low) }
      guard high < length.to_int64() else {
        raise OutOfBounds(length~, index=high)
      }
      fn stride(axis : Int32) {
        if axis < rank {
          given[axis]
        } else {
          0
        }
      }

      (stride(0), stride(1), stride(2), stride(3))
    }
  }
  { rank, extents: (nx, ny, nz, nw), strides, offset, }
}
