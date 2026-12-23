///|
/// Result of reading one array that zfpy has compressed; see
/// tools/zfpy_exchange.py for the format of the text.
pub struct Exchange {
  case : String
  /// The stream without header decompresses to the values that zfpy gets.
  reads_plain : Bool
  /// So does the one with header, and the header has the right type and shape.
  reads_full : Bool
  /// This library compresses the original array to the same bytes.
  same_bytes : Bool
  /// The streams of this library, for zfpy to read: number of the case, stream
  /// without header, stream with header.
  reply : String
}

///|
pub fn Exchange::passed(self : Exchange) -> Bool {
  self.reads_plain && self.reads_full && self.same_bytes
}

///|
priv struct Task {
  number : String
  case : String
  shape : @zfp.Shape
  mode : @zfp.Mode
  elements : String
  plain : Bytes
  full : Bytes
  digest : UInt64
}

///|
/// Reads and answers one line.
pub fn exchange(line : String) -> Exchange raise {
  let fields = line.split(" ").map(field => field.to_owned()).to_array()
  guard fields
    is [number, scalar, shape, mode, parameter, elements, plain, full, digest] else {
    fail("malformed line")
  }
  let shape : @zfp.Shape = match
    shape.split(",").to_array().map(n => @string.parse_int(n)) {
    [x] => D1(x)
    [x, y] => D2(x, y)
    [x, y, z] => D3(x, y, z)
    [x, y, z, w] => D4(x, y, z, w)
    _ => fail("malformed shape")
  }
  let mode : @zfp.Mode = match mode {
    "rate" => FixedRate(@string.parse_double(parameter))
    "precision" => FixedPrecision(@string.parse_int(parameter))
    "tolerance" => FixedAccuracy(@string.parse_double(parameter))
    "reversible" => Reversible
    _ => fail("unknown mode")
  }
  let task = {
    number,
    case: "\{number} \{scalar} \{fields[2]} \{fields[3]} \{parameter}",
    shape,
    mode,
    elements,
    plain: @hex.decode(plain),
    full: @hex.decode(full),
    digest: @string.parse_uint64(digest, radix=16),
  }
  match scalar {
    "int32" => trade((0 : Int32), task)
    "int64" => trade(0L, task)
    "float32" => trade((0 : Float), task)
    "float64" => trade((0 : Double), task)
    _ => fail("unknown type")
  }
}

///|
fn[S : Subject] trade(zero : S, task : Task) -> Exchange raise {
  let { shape, mode, elements, plain, full, digest, .. } = task
  let digits = elements.length() / shape.elements().to_int()
  let data : Array[S] = Array::makei(shape.elements().to_int(), i => {
    let word = elements[i * digits:(i + 1) * digits]
    S::from_bits(@string.parse_uint64(word, radix=16))
  })
  let into = FixedArray::make(data.length(), zero)
  @zfp.decode_into(plain, into.mut_view(), shape, mode)
  let back : @zfp.Decompressed[S] = @zfp.decompress(full)
  let our_plain = @zfp.encode(data[:], shape, mode)
  let our_full = @zfp.compress(data[:], shape, mode)
  {
    case: task.case,
    reads_plain: fnv(into) == digest,
    reads_full: back.shape == shape && fnv(back.data) == digest,
    same_bytes: our_plain == plain && our_full == full,
    reply: "\{task.number} \{@hex.encode(our_plain)} \{@hex.encode(our_full)}",
  }
}

///|
/// The hash of zfpy_exchange.py.
fn[S : Subject] fnv(data : FixedArray[S]) -> UInt64 {
  let mut hash = 14695981039346656037UL
  for x in data {
    hash = (hash ^ x.bits()) * 1099511628211UL
  }
  hash
}

///|
/// Reads the fixed samples from zfpy that come with this package.
pub fn exchange_samples() -> Array[Exchange] raise {
  zfpy_samples.iter().to_array().map(line => exchange(line))
}

///|
/// Reads samples whose rate zfpy 1.0.1 stored in the header but did not obey. Only
/// `reads_full` can be expected to hold.
pub fn exchange_ignored_rates() -> Array[Exchange] raise {
  zfpy_ignored_rates.iter().to_array().map(line => exchange(line))
}
