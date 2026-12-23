///|
/// A smooth function on a cube of 64 * 64 * 64 points.
let field : Array[Double] = Array::makei(64 * 64 * 64, i => {
  let (x, y, z) = (i % 64, i / 64 % 64, i / 4096)
  let (x, y, z) = (x.to_double() / 64, y.to_double() / 64, z.to_double() / 64)
  x * (1 - x) * y * (1 - y) + 1 / (1 + 10 * (x - z) * (x - z))
})

///|
fn bench(b : @bench.T, mode : @zfp.Mode) -> Unit raise {
  let shape : @zfp.Shape = D3(64, 64, 64)
  b.bench(name="compress", () => b.keep(try! @zfp.encode(field[:], shape, mode)))
  let bytes = @zfp.encode(field[:], shape, mode)
  b.bench(name="decompress", () => {
    let back : FixedArray[Double] = try! @zfp.decode(bytes, shape, mode)
    b.keep(back)
  })
}

///|
test "rate 16" (b : @bench.T) {
  bench(b, FixedRate(16))
}

///|
test "accuracy 1e-6" (b : @bench.T) {
  bench(b, FixedAccuracy(1.0e-6))
}

///|
test "reversible" (b : @bench.T) {
  bench(b, Reversible)
}
