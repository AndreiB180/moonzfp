///|
fn ramp(n : Int32) -> Array[Double] {
  Array::makei(n, i => (i * i % 97).to_double() / 8)
}

///|
test "lossless round trip for every shape of partial block" {
  for x in 1..<=5 {
    for y in 1..<=5 {
      for z in 1..<=5 {
        let data = ramp(x * y * z)
        let bytes = @zfp.compress(data[:], D3(x, y, z), Reversible)
        let back : @zfp.Decompressed[Double] = @zfp.decompress(bytes)
        assert_eq(back.shape, D3(x, y, z))
        assert_true(back.data[:] == data[:])
      }
    }
  }
}

///|
test "accuracy bounds the error" {
  let data = ramp(1000)
  for tolerance in [10.0, 1.0, 0.1, 1.0e-5] {
    let bytes = @zfp.compress(data[:], D2(50, 20), FixedAccuracy(tolerance))
    let back : @zfp.Decompressed[Double] = @zfp.decompress(bytes)
    for i, x in data {
      assert_true((back.data[i] - x).abs() <= tolerance)
    }
  }
}

///|
test "the size at a fixed rate is known in advance" {
  // 25 blocks of 16 values at 8 bits
  let bytes = @zfp.encode(ramp(400)[:], D2(20, 20), FixedRate(8))
  assert_eq(bytes.length(), 25 * 16)
}

///|
test "a transposed view gives the same bytes as a transposed copy" {
  let data = ramp(7 * 10)
  let copy = Array::makei(70, i => data[i % 10 * 7 + i / 10])
  assert_eq(
    @zfp.compress(data[:], D2(10, 7), Reversible, strides=[7, 1]),
    @zfp.compress(copy[:], D2(10, 7), Reversible),
  )
}

///|
test "decoding with strides leaves other elements alone" {
  let bytes = @zfp.compress(
    ([1, 2, 3, 4, 5] : Array[Int32])[:],
    D1(5),
    Reversible,
  )
  let into : FixedArray[Int32] = FixedArray::make(11, -1)
  let shape = @zfp.decompress_into(
    bytes,
    into.mut_view(),
    strides=[-2],
    offset=9,
  )
  assert_eq(shape, D1(5))
  assert_eq(into, [-1, 5, -1, 4, -1, 3, -1, 2, -1, 1, -1])
}

///|
test "header" {
  let bytes = @zfp.compress(ramp(24)[:], D3(2, 3, 4), FixedPrecision(20))
  let header = @zfp.read_header(bytes)
  assert_eq(header.scalar, Float64)
  assert_eq(header.shape, D3(2, 3, 4))
  assert_eq(header.limits.max_precision, 20)
}

///|
fn[T] error_of(run : () -> T raise @zfp.ZfpError) -> @zfp.ZfpError? {
  try run() catch {
    error => Some(error)
  } noraise {
    _ => None
  }
}

///|
test "misuse is reported" {
  let data = ramp(12)
  assert_true(
    error_of(() => @zfp.compress(data[:], D1(13), Reversible))
    is Some(OutOfBounds(..)),
  )
  assert_true(
    error_of(() => @zfp.compress(data[:], D1(0), Reversible))
    is Some(InvalidShape(_)),
  )
  assert_true(
    error_of(() => @zfp.compress(data[:], D2(4, 3), Reversible, strides=[1]))
    is Some(InvalidStrides(..)),
  )
  assert_true(
    error_of(() => @zfp.compress(data[:], D1(12), Reversible, strides=[-1]))
    is Some(OutOfBounds(..)),
  )
  // strides whose products overflow Int
  assert_true(
    error_of(() => {
      @zfp.compress(data[:], D1(5), Reversible, strides=[0x40000000])
    })
    is Some(OutOfBounds(..)),
  )
  assert_true(
    error_of(() => @zfp.compress(data[:], D1(12), FixedRate(0)))
    is Some(InvalidMode(_)),
  )
  assert_true(
    error_of(() => @zfp.compress(data[:], D1(12), FixedAccuracy(-1)))
    is Some(InvalidMode(_)),
  )
  // a block that cannot even hold its exponent
  let tight = @zfp.Expert({
    min_bits: 0,
    max_bits: 11,
    max_precision: 64,
    min_exponent: -1074,
  })
  assert_true(
    error_of(() => @zfp.compress(data[:], D1(12), tight))
    is Some(InvalidMode(_)),
  )
  let whole : Array[Int32] = [1, 2]
  assert_true(
    error_of(() => @zfp.compress(whole[:], D1(2), FixedAccuracy(1)))
    is Some(InvalidMode(_)),
  )
}

///|
test "lossy modes refuse infinities and say where" {
  let data = ramp(100)
  data[57] = 1.0 / 0.0
  let run = mode => error_of(() => @zfp.compress(data[:], D2(10, 10), mode))
  assert_true(run(FixedRate(8)) is Some(NonFinite(4, 4, 0, 0)))
  assert_true(run(Reversible) is None)
}

///|
test "damaged input is reported" {
  let bytes = @zfp.compress(ramp(100)[:], D1(100), Reversible)
  let run = (bytes : BytesView) => {
    error_of(() => (@zfp.decompress(bytes) : @zfp.Decompressed[Double]))
  }
  assert_true(run(bytes) is None)
  assert_true(run(b"") is Some(BadHeader))
  assert_true(run(b"zfp\x04 an older version") is Some(BadHeader))
  assert_true(run(bytes[:bytes.length() / 2]) is Some(Truncated))
  let wrong = error_of(() => (@zfp.decompress(bytes) : @zfp.Decompressed[Float]))
  assert_true(wrong is Some(TypeMismatch(expected=Float32, actual=Float64)))
}

///|
test "arbitrary bytes never crash the decoder" {
  let mut state = 1UL
  let next = () => {
    state = state * 6364136223846793005UL + 1442695040888963407UL
    state >> 33
  }
  let modes : Array[@zfp.Mode] = [
    Reversible,
    FixedRate(10),
    FixedAccuracy(0.01),
  ]
  for _ in 0..<2000 {
    let good = @zfp.compress(
      ramp(60)[:],
      D2(6, 10),
      modes[(next() % 3).to_int()],
    )
    let bad = good.to_fixedarray()
    for _ in 0..<3 {
      bad[4 + (next() % (bad.length() - 4).to_uint64()).to_int()] = next().to_byte()
    }
    let bad = Bytes::from_array(bad)
    // any result is fine, as long as it is a value or a ZfpError
    ignore(error_of(() => (@zfp.decompress(bad) : @zfp.Decompressed[Double])))
    ignore(error_of(() => (@zfp.decompress(bad) : @zfp.Decompressed[Int32])))
  }
}

///|
test "cases that the reference gets wrong" {
  // see tools/upstream_checks.c: a block of zeros where blocks have a least size
  let padded = @zfp.Expert({
    min_bits: 200,
    max_bits: 16658,
    max_precision: 64,
    min_exponent: -1075,
  })
  let data = [0.0, 0, 0, 0, 1, 2, 3, 4]
  let back = @zfp.decode(@zfp.encode(data[:], D1(8), padded), D1(8), padded)
  assert_true(back[:] == data[:])
  // and blocks of tiny numbers in single precision
  let tiny : Array[Float] = [1.0e-30, 2.0e-30, -1.0e-30, 0]
  let mode = @zfp.FixedPrecision(32)
  let back = @zfp.decode(@zfp.encode(tiny[:], D1(4), mode), D1(4), mode)
  for i, x in tiny {
    assert_true((back[i] - x).abs() < 1.0e-36)
  }
}

///|
test "every error has a message" {
  let errors : Array[@zfp.ZfpError] = [
    InvalidShape(D2(0, 5)),
    OutOfBounds(length=10, index=12),
    InvalidStrides(expected=2, actual=1),
    InvalidMode("precision must be between 1 and 64"),
    NonFinite(4, 8, 0, 0),
    BadHeader,
    TypeMismatch(expected=Float32, actual=Int64),
    Truncated,
    NotFixedRate,
    OutsideShape(P3(1, 2, 9), D3(4, 5, 6)),
    OutsideShape(P1(7), D4(1, 2, 3, 4)),
  ]
  assert_eq(errors.map(error => "\{error}"), [
    "an array of 0 x 5 is empty or too large", "the array has 10 elements, but the shape reaches index 12",
    "one stride per dimension is needed, 2 and not 1", "precision must be between 1 and 64",
    "the block at (4, 8, 0, 0) has an infinity or NaN, which only Reversible can store",
    "the data does not start with a supported zfp header", "the elements are of type Int64, not Float32",
    "the data ends before the last block", "only arrays with a fixed rate can be read in parts",
    "the position (1, 2, 9) does not fit an array of 4 x 5 x 6", "the position (7) does not fit an array of 1 x 2 x 3 x 4",
  ])
}
