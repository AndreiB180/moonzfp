///|
/// Everything that can go wrong. The reference implementation answers most of
/// these with a zero return value or with undefined behaviour.
#derive(Eq, Debug)
pub(all) suberror ZfpError {
  /// A dimension is not positive or too large for the header.
  InvalidShape(Shape)
  /// The array has `length` elements, but the shape, strides and offset reach the
  /// index `index`.
  OutOfBounds(length~ : Int32, index~ : Int64)
  /// One stride per dimension is needed.
  InvalidStrides(expected~ : Int32, actual~ : Int32)
  /// The parameter of the compression mode is out of range, or the mode does not
  /// apply to the scalar type.
  InvalidMode(String)
  /// Lossy modes cannot represent infinities and NaNs. The coordinates are those
  /// of the first element of the offending block. `Reversible` accepts all values.
  NonFinite(Int32, Int32, Int32, Int32)
  /// The data does not start with a zfp header of a supported version.
  BadHeader
  /// The data holds elements of another type.
  TypeMismatch(expected~ : ScalarType, actual~ : ScalarType)
  /// The data ends before the last block.
  Truncated
  /// Only arrays that were compressed with a fixed rate can be read in parts.
  NotFixedRate
  /// The position, or the box that starts there, is not inside of an array of this
  /// shape, or has another number of dimensions.
  OutsideShape(Position, Shape)
}

///|
/// A message in English.
pub impl Show for ZfpError with fn output(self, logger) {
  let message = match self {
    InvalidShape(shape) =>
      "an array of \{shape.describe()} is empty or too large"
    OutOfBounds(length~, index~) =>
      "the array has \{length} elements, but the shape reaches index \{index}"
    InvalidStrides(expected~, actual~) =>
      "one stride per dimension is needed, \{expected} and not \{actual}"
    InvalidMode(reason) => reason
    NonFinite(x, y, z, w) =>
      "the block at (\{x}, \{y}, \{z}, \{w}) has an infinity or NaN, which only Reversible can store"
    BadHeader => "the data does not start with a supported zfp header"
    TypeMismatch(expected~, actual~) =>
      "the elements are of type \{actual.name()}, not \{expected.name()}"
    Truncated => "the data ends before the last block"
    NotFixedRate => "only arrays with a fixed rate can be read in parts"
    OutsideShape(position, shape) =>
      "the position \{position.describe()} does not fit an array of \{shape.describe()}"
  }
  logger.write_string(message)
}

///|
fn Shape::describe(self : Shape) -> String {
  match self {
    D1(x) => "\{x}"
    D2(x, y) => "\{x} x \{y}"
    D3(x, y, z) => "\{x} x \{y} x \{z}"
    D4(x, y, z, w) => "\{x} x \{y} x \{z} x \{w}"
  }
}

///|
fn Position::describe(self : Position) -> String {
  match self {
    P1(x) => "(\{x})"
    P2(x, y) => "(\{x}, \{y})"
    P3(x, y, z) => "(\{x}, \{y}, \{z})"
    P4(x, y, z, w) => "(\{x}, \{y}, \{z}, \{w})"
  }
}

///|
fn ScalarType::name(self : ScalarType) -> String {
  match self {
    Int32 => "Int32"
    Int64 => "Int64"
    Float32 => "Float32"
    Float64 => "Float64"
  }
}
