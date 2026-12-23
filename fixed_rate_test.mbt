///|
/// Compares every element and many boxes with the result of `decompress`.
fn[S : @zfp.Scalar + Eq] compare_with_decompress(
  data : Array[S],
  shape : @zfp.Shape,
  rate : Double,
) -> Unit raise {
  let bytes = @zfp.compress(data[:], shape, FixedRate(rate))
  let whole : @zfp.Decompressed[S] = @zfp.decompress(bytes)
  let reader : @zfp.FixedRateReader[S] = @zfp.FixedRateReader::open(bytes)
  let plain : @zfp.FixedRateReader[S] = @zfp.FixedRateReader::open_plain(
    @zfp.encode(data[:], shape, FixedRate(rate)),
    shape,
    rate~,
  )
  assert_eq(reader.shape(), shape)
  let (nx, ny, nz, nw) = match shape {
    D1(x) => (x, 1, 1, 1)
    D2(x, y) => (x, y, 1, 1)
    D3(x, y, z) => (x, y, z, 1)
    D4(x, y, z, w) => (x, y, z, w)
  }
  fn position(x : Int32, y : Int32, z : Int32, w : Int32) -> @zfp.Position {
    match shape {
      D1(_) => P1(x)
      D2(_) => P2(x, y)
      D3(_) => P3(x, y, z)
      D4(_) => P4(x, y, z, w)
    }
  }

  fn extent(x : Int32, y : Int32, z : Int32, w : Int32) -> @zfp.Shape {
    match shape {
      D1(_) => D1(x)
      D2(_) => D2(x, y)
      D3(_) => D3(x, y, z)
      D4(_) => D4(x, y, z, w)
    }
  }

  fn index(x : Int32, y : Int32, z : Int32, w : Int32) {
    x + nx * (y + ny * (z + nz * w))
  }

  // in an order that jumps between blocks
  let total = data.length()
  for n in 0..<total {
    let i = n * 7919 % total
    let at = position(
      i % nx,
      i / nx % ny,
      i / (nx * ny) % nz,
      i / (nx * ny * nz),
    )
    assert_true(reader.get(at) == whole.data[i])
    assert_true(plain.get(at) == whole.data[i])
  }
  let mut state = 1U
  fn below(n : Int32) {
    state = state * 1664525 + 1013904223
    ((state >> 8) % n.reinterpret_as_uint()).reinterpret_as_int()
  }

  for _ in 0..<60 {
    let (x, y, z, w) = (below(nx), below(ny), below(nz), below(nw))
    let (sx, sy, sz, sw) = (
      1 + below(nx - x),
      1 + below(ny - y),
      1 + below(nz - z),
      1 + below(nw - w),
    )
    let part = reader.read(position(x, y, z, w), extent(sx, sy, sz, sw))
    assert_eq(part.length(), sx * sy * sz * sw)
    for l in 0..<sw {
      for k in 0..<sz {
        for j in 0..<sy {
          for i in 0..<sx {
            assert_true(
              part[i + sx * (j + sy * (k + sz * l))] ==
              whole.data[index(x + i, y + j, z + k, w + l)],
            )
          }
        }
      }
    }
  }
}

///|
test "parts of fixed-rate arrays equal the whole" {
  let shapes : Array[@zfp.Shape] = [
    D1(1),
    D1(103),
    D2(17, 14),
    D2(3, 40),
    D3(9, 6, 7),
    D4(5, 6, 3, 9),
  ]
  for shape in shapes {
    let n = shape.elements().to_int()
    let wave = ramp(n)
    for rate in [3.25, 11.0] {
      compare_with_decompress(wave, shape, rate)
      compare_with_decompress(wave.map(x => Float::from_double(x)), shape, rate)
      compare_with_decompress(wave.map(x => (x * 1.0e6).to_int()), shape, rate)
      compare_with_decompress(
        wave.map(x => (x * 1.0e15).to_int64()),
        shape,
        rate,
      )
    }
  }
}

///|
test "what cannot be read in parts is refused" {
  let data = ramp(100)
  let open = (bytes : BytesView) => {
    error_of(() => {
      (@zfp.FixedRateReader::open(bytes) : @zfp.FixedRateReader[Double])
    })
  }
  let good = @zfp.compress(data[:], D2(10, 10), FixedRate(8))
  assert_true(open(good) is None)
  assert_true(open(good[:good.length() - 8]) is Some(Truncated))
  let modes : Array[@zfp.Mode] = [
    Reversible,
    FixedPrecision(20),
    FixedAccuracy(0.1),
    // equal limits, but lossless blocks of zeros may be shorter
    Expert({
      min_bits: 500,
      max_bits: 500,
      max_precision: 64,
      min_exponent: -1075,
    }),
  ]
  for mode in modes {
    let bytes = @zfp.compress(data[:], D2(10, 10), mode)
    assert_true(open(bytes) is Some(NotFixedRate))
  }
  let wrong = error_of(() => {
    (@zfp.FixedRateReader::open(good) : @zfp.FixedRateReader[Int64])
  })
  assert_true(wrong is Some(TypeMismatch(..)))
}

///|
test "positions outside of the array are refused" {
  let bytes = @zfp.compress(ramp(70)[:], D2(10, 7), FixedRate(8))
  let reader : @zfp.FixedRateReader[Double] = @zfp.FixedRateReader::open(bytes)
  let positions : Array[@zfp.Position] = [
    P2(10, 0),
    P2(0, 7),
    P2(-1, 0),
    P1(3),
    P3(0, 0, 0),
  ]
  for at in positions {
    assert_true(error_of(() => reader.get(at)) is Some(OutsideShape(_, _)))
  }
  let boxes : Array[(@zfp.Position, @zfp.Shape)] = [
    (P2(8, 0), D2(3, 1)),
    (P2(0, 6), D2(1, 2)),
    (P2(-1, 0), D2(2, 1)),
    (P2(0, 0), D1(5)),
    (P2(9, 0), D2(0x1000000, 1)),
  ]
  for box in boxes {
    assert_true(
      error_of(() => reader.read(box.0, box.1)) is Some(OutsideShape(_, _)),
    )
  }
  assert_true(
    error_of(() => reader.read(P2(0, 0), D2(0, 1))) is Some(InvalidShape(_)),
  )
}

///|
test "a size without room for the exponent is not a fixed size" {
  // zfpy 1.0.1 writes such headers, with blocks as large as they need to be
  let bytes = @zfp.compress(ramp(13)[:], D1(13), FixedRate(3)).to_fixedarray()
  // the mode fills the last 12 bits of the 96-bit header; 0 stands for one bit
  bytes[10] = bytes[10] & 0x0f
  bytes[11] = 0
  let bytes = Bytes::from_array(bytes)
  assert_eq(@zfp.read_header(bytes).limits.max_bits, 1)
  let opened = error_of(() => {
    (@zfp.FixedRateReader::open(bytes) : @zfp.FixedRateReader[Double])
  })
  assert_true(opened is Some(NotFixedRate))
}
