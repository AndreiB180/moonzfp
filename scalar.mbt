///|
/// The four element types of zfp.
#derive(Eq, Debug)
pub(all) enum ScalarType {
  Int32
  Int64
  Float32
  Float64
}

///|
/// Element types that can be compressed: `Int`, `Int64`, `Float` and `Double`.
/// The trait is sealed because the format has no room for others.
pub trait Scalar {
  fn scalar_type() -> ScalarType
  fn zero() -> Self
  /// Encodes a whole array. Used by `compress` and `encode`.
  fn encode_blocks(ArrayView[Self], Layout, @block.Limits, @bitstream.BitWriter) -> Unit raise ZfpError
  /// Decodes a whole array. Used by `decompress` and `decode`.
  fn decode_blocks(
    MutArrayView[Self],
    Layout,
    @block.Limits,
    @bitstream.BitReader,
  ) -> Unit raise ZfpError
  /// Decodes a box of an array with a fixed rate. Used by `FixedRateReader`.
  fn decode_part(MutArrayView[Self], Part, @bitstream.BitReader) -> Unit
}

///|
/// Runs every block of an array through `encode`. `to_lane` is the only thing that
/// depends on the element type rather than on its width.
fn[S, L : @block.Lane] encode_field(
  data : ArrayView[S],
  layout : Layout,
  limits : @block.Limits,
  to_lane : (S) -> L,
  encode : (@block.BlockCodec[L]) -> Unit raise @block.NonFinite,
) -> Unit raise ZfpError {
  let codec = @block.BlockCodec(rank=layout.rank, limits~)
  for_each_block(layout, window => {
    window.gather(data, codec.values, to_lane)
    encode(codec) catch {
      NonFinite => raise NonFinite(window.x, window.y, window.z, window.w)
    }
  })
}

///|
/// Counterpart of `encode_field`.
fn[S, L : @block.Lane] decode_field(
  data : MutArrayView[S],
  layout : Layout,
  limits : @block.Limits,
  input : @bitstream.BitReader,
  from_lane : (L) -> S,
  decode : (@block.BlockCodec[L]) -> Unit,
) -> Unit raise ZfpError {
  let codec = @block.BlockCodec(rank=layout.rank, limits~)
  for_each_block(layout, window => {
    decode(codec)
    guard !input.overrun() else { raise Truncated }
    window.scatter(codec.values, data, from_lane)
  })
}

///|
pub impl Scalar for Int32 with fn scalar_type() {
  Int32
}

///|
pub impl Scalar for Int32 with fn zero() {
  0
}

///|
pub impl Scalar for Int32 with fn encode_blocks(data, layout, limits, out) {
  encode_field(data, layout, limits, x => x, codec => codec.encode_integers(out))
}

///|
pub impl Scalar for Int32 with fn decode_blocks(data, layout, limits, input) {
  decode_field(data, layout, limits, input, (x : Int32) => x, codec => {
    codec.decode_integers(input)
  })
}

///|
pub impl Scalar for Int64 with fn scalar_type() {
  Int64
}

///|
pub impl Scalar for Int64 with fn zero() {
  0L
}

///|
pub impl Scalar for Int64 with fn encode_blocks(data, layout, limits, out) {
  encode_field(data, layout, limits, x => x, codec => codec.encode_integers(out))
}

///|
pub impl Scalar for Int64 with fn decode_blocks(data, layout, limits, input) {
  decode_field(data, layout, limits, input, (x : Int64) => x, codec => {
    codec.decode_integers(input)
  })
}

///|
pub impl Scalar for Float with fn scalar_type() {
  Float32
}

///|
pub impl Scalar for Float with fn zero() {
  0.0
}

///|
pub impl Scalar for Float with fn encode_blocks(data, layout, limits, out) {
  encode_field(data, layout, limits, x => x.reinterpret_as_int(), codec => {
    codec.encode_reals(out)
  })
}

///|
pub impl Scalar for Float with fn decode_blocks(data, layout, limits, input) {
  decode_field(
    data,
    layout,
    limits,
    input,
    (x : Int32) => Float::reinterpret_from_int(x),
    codec => codec.decode_reals(input),
  )
}

///|
pub impl Scalar for Double with fn scalar_type() {
  Float64
}

///|
pub impl Scalar for Double with fn zero() {
  0.0
}

///|
pub impl Scalar for Double with fn encode_blocks(data, layout, limits, out) {
  encode_field(data, layout, limits, x => x.reinterpret_as_int64(), codec => {
    codec.encode_reals(out)
  })
}

///|
pub impl Scalar for Double with fn decode_blocks(data, layout, limits, input) {
  decode_field(
    data,
    layout,
    limits,
    input,
    (x : Int64) => x.reinterpret_as_double(),
    codec => codec.decode_reals(input),
  )
}

///|
pub impl Scalar for Int32 with fn decode_part(out, part, input) {
  decode_box(out, part, input, (x : Int32) => x, codec => {
    codec.decode_integers(input)
  })
}

///|
pub impl Scalar for Int64 with fn decode_part(out, part, input) {
  decode_box(out, part, input, (x : Int64) => x, codec => {
    codec.decode_integers(input)
  })
}

///|
pub impl Scalar for Float with fn decode_part(out, part, input) {
  decode_box(out, part, input, (x : Int32) => Float::reinterpret_from_int(x), codec => {
    codec.decode_reals(input)
  })
}

///|
pub impl Scalar for Double with fn decode_part(out, part, input) {
  decode_box(out, part, input, (x : Int64) => x.reinterpret_as_double(), codec => {
    codec.decode_reals(input)
  })
}
