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
