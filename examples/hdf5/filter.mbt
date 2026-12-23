///|
/// The zfp filter of HDF5 (H5Z-ZFP, registered as number 32013), for files read by
/// Zz04321/moon-hdf5.
///
/// The first parameter of the filter holds version numbers. The others are a zfp
/// header with the type and shape of a chunk and the compression parameters. The
/// chunks themselves have no header.
struct ZfpFilter {}

///|
impl @h5.Hdf5CustomFilter for ZfpFilter with fn id(_) {
  32013
}

///|
impl @h5.Hdf5CustomFilter for ZfpFilter with fn name(_) {
  "zfp"
}

///|
/// Decompresses one chunk into the little-endian bytes of its elements.
impl @h5.Hdf5CustomFilter for ZfpFilter with fn decode(
  _,
  data,
  parameters,
  element_size,
  expected_size,
) {
  let header = Buffer()
  for word in parameters[parameters.length().min(1):] {
    header.write_uint_le(word)
  }
  let out = Buffer(capacity=expected_size)
  try {
    let header = @zfp.read_header(header.to_bytes())
    let size = header.shape.elements() * element_size.to_int64()
    guard size == expected_size.to_int64() else {
      raise @h5.InvalidField("the zfp header does not fit the chunk")
    }
    let mode : @zfp.Mode = Expert(header.limits)
    match header.scalar {
      Int32 =>
        for x in (@zfp.decode(data, header.shape, mode) : FixedArray[Int32]) {
          out.write_int_le(x)
        }
      Int64 =>
        for x in (@zfp.decode(data, header.shape, mode) : FixedArray[Int64]) {
          out.write_int64_le(x)
        }
      Float32 =>
        for x in (@zfp.decode(data, header.shape, mode) : FixedArray[Float]) {
          out.write_float_le(x)
        }
      Float64 =>
        for x in (@zfp.decode(data, header.shape, mode) : FixedArray[Double]) {
          out.write_double_le(x)
        }
    }
  } catch {
    error => raise InvalidField("zfp filter: \{error}")
  }
  out.to_bytes()
}
