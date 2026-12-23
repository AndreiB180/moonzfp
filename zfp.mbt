///|
/// A decompressed array.
pub struct Decompressed[S] {
  shape : Shape
  /// The elements, x varying fastest.
  data : FixedArray[S]
}

///|
/// Compresses an array into self-describing bytes: a header with the element type,
/// the shape and the mode, followed by the blocks. This is the layout written by
/// `zfpy.compress_numpy` and by the `zfp -h` command.
///
/// By default the elements of `data` are contiguous with x varying fastest. For
/// other arrangements give one stride per dimension and the index of the first
/// element; see `encode`.
///
/// ```mbt check
/// test {
///   let wave = Array::makei(1000, i => {
///     let t = i.to_double() / 1000
///     t * (1 - t)
///   })
///   let bytes = @zfp.compress(wave[:], D1(1000), FixedAccuracy(0.001))
///   assert_true(bytes.length() < 8000 / 6)
///   let back : @zfp.Decompressed[Double] = @zfp.decompress(bytes)
///   assert_eq(back.shape, D1(1000))
///   assert_true((back.data[17] - wave[17]).abs() <= 0.001)
/// }
/// ```
pub fn[S : Scalar] compress(
  data : ArrayView[S],
  shape : Shape,
  mode : Mode,
  strides? : ArrayView[Int32],
  offset~ : Int32 = 0,
) -> Bytes raise ZfpError {
  let layout = Layout::new(shape, strides, offset, length=data.length())
  let limits = mode.limits(S::scalar_type(), shape.rank())
  let out = writer_for(limits, shape)
  Header::write({ scalar: S::scalar_type(), shape, limits, }, out)
  S::encode_blocks(data, layout, limits, out)
  out.finish()
}

///|
/// Restores an array written by `compress` or by any zfp program that includes
/// the full header. The element type must be the one that was compressed; use
/// `read_header` to find out when it is not known.
pub fn[S : Scalar] decompress(
  bytes : BytesView,
) -> Decompressed[S] raise ZfpError {
  let input = @bitstream.BitReader(bytes)
  let header = Header::read(input)
  let expected = S::scalar_type()
  guard header.scalar == expected else {
    raise TypeMismatch(expected~, actual=header.scalar)
  }
  let data = allocate(header.shape, header.limits, bytes)
  let layout = Layout::new(header.shape, None, 0, length=data.length())
  S::decode_blocks(data.mut_view(), layout, header.limits, input)
  { shape: header.shape, data, }
}

///|
/// Like `decompress`, but stores the elements in an existing array, optionally with
/// strides as described for `encode`. The shape comes from the header; an
/// arrangement that does not fit into `data` is rejected. Elements that are not
/// part of the arrangement keep their values. Returns the shape.
pub fn[S : Scalar] decompress_into(
  bytes : BytesView,
  data : MutArrayView[S],
  strides? : ArrayView[Int32],
  offset~ : Int32 = 0,
) -> Shape raise ZfpError {
  let input = @bitstream.BitReader(bytes)
  let header = Header::read(input)
  let expected = S::scalar_type()
  guard header.scalar == expected else {
    raise TypeMismatch(expected~, actual=header.scalar)
  }
  let layout = Layout::new(header.shape, strides, offset, length=data.length())
  S::decode_blocks(data, layout, header.limits, input)
  header.shape
}

///|
/// Reads the element type, shape and parameters of a compressed array without
/// decompressing it.
pub fn read_header(bytes : BytesView) -> Header raise ZfpError {
  Header::read(@bitstream.BitReader(bytes))
}

///|
/// Compresses an array without a header. The reader has to know the type, shape
/// and mode; prefer `compress` unless an outer container stores them.
///
/// Element `(x, y, z, w)` is `data[offset + x*sx + y*sy + z*sz + w*sw]`, where
/// `strides` is `[sx, sy, sz, sw]`, cut to the number of dimensions. Strides may be
/// negative or permuted. Arrangements that reach outside of `data` are rejected.
pub fn[S : Scalar] encode(
  data : ArrayView[S],
  shape : Shape,
  mode : Mode,
  strides? : ArrayView[Int32],
  offset~ : Int32 = 0,
) -> Bytes raise ZfpError {
  let layout = Layout::new(shape, strides, offset, length=data.length())
  let limits = mode.limits(S::scalar_type(), shape.rank())
  let out = writer_for(limits, shape)
  S::encode_blocks(data, layout, limits, out)
  out.finish()
}

///|
/// Restores an array written by `encode` with the same shape and mode.
pub fn[S : Scalar] decode(
  bytes : BytesView,
  shape : Shape,
  mode : Mode,
) -> FixedArray[S] raise ZfpError {
  shape.validate()
  let data = allocate(shape, mode.limits(S::scalar_type(), shape.rank()), bytes)
  decode_into(bytes, data.mut_view(), shape, mode)
  data
}

///|
/// Like `decode`, but stores the elements in an existing array, optionally with
/// strides as described for `encode`. Elements that are not part of the
/// arrangement keep their values.
pub fn[S : Scalar] decode_into(
  bytes : BytesView,
  data : MutArrayView[S],
  shape : Shape,
  mode : Mode,
  strides? : ArrayView[Int32],
  offset~ : Int32 = 0,
) -> Unit raise ZfpError {
  let layout = Layout::new(shape, strides, offset, length=data.length())
  let limits = mode.limits(S::scalar_type(), shape.rank())
  S::decode_blocks(data, layout, limits, @bitstream.BitReader(bytes))
}

///|
/// Allocates the output array, but not before checking that `bytes` can possibly
/// hold that many blocks. Keeps a few corrupt bytes from claiming gigabytes.
fn[S : Scalar] allocate(
  shape : Shape,
  limits : @block.Limits,
  bytes : BytesView,
) -> FixedArray[S] raise ZfpError {
  let least = shape.blocks() * limits.min_bits.max(1).to_int64()
  guard least <= bytes.length().to_int64() * 8 else { raise Truncated }
  let elements = shape.elements()
  guard elements <= 0x7fffffff else { raise InvalidShape(shape) }
  FixedArray::make(elements.to_int(), S::zero())
}

///|
/// A writer that starts with the final size if the rate is fixed.
fn writer_for(limits : @block.Limits, shape : Shape) -> @bitstream.BitWriter {
  let bits = shape.blocks() * limits.min_bits.to_int64() + 256
  BitWriter(capacity_bits=bits.clamp(min=1024, max=0x7fffffff).to_int())
}
