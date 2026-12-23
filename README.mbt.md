# zfp for MoonBit

Compression for one- to four-dimensional arrays of `Int`, `Int64`, `Float` and
`Double`. This is a MoonBit implementation of the [zfp](https://github.com/LLNL/zfp)
format by Lawrence Livermore National Laboratory. It is not a binding: it runs on
the native, wasm, wasm-gc and js backends without C code.

Status: draft. The codec is complete for serial compression; the compressed-array
classes, parallel execution and command-line tool of the original are not included.

## Use

```mbt check
///|
test "readme" {
  // a 100 x 80 image, x varying fastest
  let image = Array::makei(100 * 80, i => {
    let (x, y) = ((i % 100).to_double(), (i / 100).to_double())
    x * y / 1000
  })
  // every value is off by at most 0.001
  let bytes = @zfp.compress(image[:], D2(100, 80), FixedAccuracy(0.001))
  // type, shape and mode are stored in a header
  let back : @zfp.Decompressed[Double] = @zfp.decompress(bytes)
  assert_eq(back.shape, D2(100, 80))
  assert_true((back.data[4242] - image[4242]).abs() <= 0.001)
}
```

| Mode | Guarantee |
| --- | --- |
| `FixedRate(bits)` | bits per value, hence the size |
| `FixedPrecision(planes)` | number of bit planes kept, roughly the relative error |
| `FixedAccuracy(tolerance)` | absolute error; floating point only |
| `Reversible` | bit-for-bit equality |
| `Expert(limits)` | the four limits of the block codec |

Arrays that are not contiguous are described with `strides` and `offset`.
Everything that can go wrong is a `ZfpError`; damaged input never aborts the
program.

## Design

- `Int` and `Float` share one codec instance, `Int64` and `Double` another. A real
  number enters the codec as its bit pattern, so only the trait `Lane` (32 or 64
  bits) separates the two.
- Coefficients are transposed into bit planes before coding. The embedded coder
  sees rows of bits and knows neither the element type nor the dimensionality.
  The original has separate routines for up to 64 and for 256 coefficients.
- `Shape`, `Mode` and `ZfpError` are enums. A shape cannot have a missing
  dimension, and a mode cannot be combined with parameters of another one.
- An array layout is checked once, when it is created. The block loops cannot
  leave the array.

## Conformance

The reference is commit `2a564ed1b2e0490e0db79f0e8129046175f2f245`.

- All 432 checksums in `tests/constants/checksums` match on native, wasm and wasm-gc.
  On js 424 match; the other 8 have signaling NaNs as input, which JavaScript
  turns into quiet NaNs before this library sees them.
  Run `moon run --release --target native cmd/conformance`.
- `cmd/differential` and `tools/differential.c` compress and decompress the same
  random arrays with both implementations, including headers, strides and expert
  parameters. Of 20000 cases, 19992 give identical bytes and values.
  The other 8 contain blocks of subnormal numbers in a lossy mode, where the
  reference converts an infinity to an integer, which C leaves undefined.

## How this port was made

The first version was written in one evening with AI coding tools. Nothing here
is trusted because it was reviewed; it is trusted because the 432 reference
checksums, the differential run against the C library and the mutation checks
agree. [docs/porting-notes.zh.md](docs/porting-notes.zh.md) (Chinese) records what
those checks caught and what they did not.

## Differences from the original

- Lossy modes reject infinities and NaNs. The original has undefined behaviour.
- With `Expert` limits that ask for lossless coding and a minimum block size, blocks
  of zeros are padded to that size. The original does not pad them when writing but
  skips the padding when reading.

## License

BSD 3-Clause. zfp is Copyright (c) 2014-2023, Lawrence Livermore National Security,
LLC; see `LICENSE.zfp` and `NOTICE.zfp`.
