# zfp for MoonBit

[![CI](https://github.com/AndreiB180/moonzfp/actions/workflows/ci.yml/badge.svg)](https://github.com/AndreiB180/moonzfp/actions/workflows/ci.yml)

Compression for one- to four-dimensional arrays of `Int`, `Int64`, `Float` and
`Double`, lossy with a bound you choose or lossless. This is a MoonBit
implementation of the [zfp](https://github.com/LLNL/zfp) format by Lawrence
Livermore National Laboratory. It is not a binding: it runs on the native, wasm,
wasm-gc and js backends without C code and without dependencies.

zfp is one of the usual codecs for simulation output, climate data and imagery
inside of Zarr and HDF5 files. With this library MoonBit programs, also those in a
browser, read and write such data. Streams are the same bytes that the C library
and Python's `zfpy` produce.

The codec is complete for serial compression. The compressed-array classes,
parallel execution and the command-line tool of the original are not included.

## Install

    moon add AndreiB180/zfp

The package is not on mooncakes.io yet. Until then, clone this repository next to
your module, add `"AndreiB180/zfp@0.1.0"` to the imports in your `moon.mod`, and join
the two in a workspace: `moon work init my-module moonzfp`.
Developed with moon 0.1.20261218 and moonc v1.0.0-rc3.

In `moon.pkg`:

    import {
      "AndreiB180/zfp",
    }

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

### Modes

| Mode | Guarantee |
| --- | --- |
| `FixedRate(bits)` | bits per value, hence the size |
| `FixedPrecision(planes)` | number of bit planes kept, roughly the relative error |
| `FixedAccuracy(tolerance)` | absolute error; floating point only |
| `Reversible` | bit-for-bit equality |
| `Expert(limits)` | the four limits of the block codec |

```mbt check
///|
let wave : Array[Double] = Array::makei(64 * 64, i => {
  let (x, y) = ((i % 64).to_double() / 64, (i / 64).to_double() / 64)
  1 + x * (1 - x) * y
})

///|
fn restored(bytes : Bytes) -> FixedArray[Double] raise {
  (@zfp.decompress(bytes) : @zfp.Decompressed[Double]).data
}

///|
test "fixed rate: 8 bits per value, known before compressing" {
  let bytes = @zfp.compress(wave[:], D2(64, 64), FixedRate(8))
  assert_eq(bytes.length(), 16 + 64 * 64)
}

///|
test "fixed precision: small values keep their digits, too" {
  let bytes = @zfp.compress(wave[:], D2(64, 64), FixedPrecision(24))
  assert_true((restored(bytes)[100] / wave[100] - 1).abs() < 1.0e-5)
}

///|
test "fixed accuracy: the error stays below the tolerance" {
  let bytes = @zfp.compress(wave[:], D2(64, 64), FixedAccuracy(1.0e-4))
  assert_true(bytes.length() * 10 < 64 * 64 * 8)
  for i, x in restored(bytes) {
    assert_true((x - wave[i]).abs() <= 1.0e-4)
  }
}

///|
test "reversible: nothing is lost" {
  let bytes = @zfp.compress(wave[:], D2(64, 64), Reversible)
  assert_true(restored(bytes)[:] == wave[:])
}

///|
test "expert: at most 2^-10 off, unless a block would take over 300 bits" {
  let mode = @zfp.Expert({
    min_bits: 0,
    max_bits: 300,
    max_precision: 64,
    min_exponent: -10,
  })
  let bytes = @zfp.compress(wave[:], D2(64, 64), mode)
  assert_eq(@zfp.read_header(bytes).limits.min_exponent, -10)
}
```

`encode` and `decode` do the same without a header, for containers that store the
type, shape and mode themselves. Arrays that are not contiguous are described with
`strides` and `offset`. Everything that can go wrong is a `ZfpError`; damaged input
never aborts the program.

### Reading a part of an array

At a fixed rate all blocks have the same size, so any of them can be decoded without
the ones before it:

```mbt check
///|
test "a part of a fixed-rate array" {
  let bytes = @zfp.compress(wave[:], D2(64, 64), FixedRate(16))
  let reader : @zfp.FixedRateReader[Double] = @zfp.FixedRateReader::open(bytes)
  // one element
  assert_true((reader.get(P2(10, 50)) - wave[10 + 64 * 50]).abs() < 0.001)
  // 5 x 2 elements from (30, 40) on; decodes two of the 256 blocks
  let part = reader.read(P2(30, 40), D2(5, 2))
  assert_eq(part.length(), 10)
  assert_true((part[4 + 5 * 1] - wave[34 + 64 * 41]).abs() < 0.001)
}
```

`FixedRateReader::open_plain` does this for data without a header.

## Examples

The directory `examples` is a module of its own, so that its dependencies do not
become those of the library. Run these from the root of the repository, after one
`moon update`:

- `moon run examples/zarr` reads a [Zarr](https://zarr.dev) array that zarr-python
  has compressed with the `zfpy` codec of numcodecs: a terrain model of 344 x 403
  heights in 12 chunks. It parses the metadata, decompresses the chunks, draws the
  terrain and compares all 138632 values with a hash of the original. Pass
  `examples/data/elevation_v2.zarr` for the same data in version 2 of the format.
  The Zarr package on mooncakes.io, `zlhahaha/zarr` 0.10.1, has a closed list of
  codecs, so the example reads the metadata itself.
- `moon run examples/hdf5` reads an HDF5 file written with the zfp filter (H5Z-ZFP).
  `Zz04321/moon-hdf5` accepts filters from outside; `examples/hdf5/filter.mbt` is
  the adapter, in about 60 lines.

`tools/make_samples.py` has written both files, without this library.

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
- Reading parts is a type, `FixedRateReader`, and not a parameter of `decode`. A
  reader can only be created from data that permits it: opening checks that the
  blocks have equal size and that the last one is there. Afterwards the only
  possible error is a position outside of the array. Positions are enums like
  shapes, so `P2` in a three-dimensional array is an error and not a silent zero.
  The reader does not decode a block again for neighbouring elements.

## Conformance

The reference is commit `2a564ed1b2e0490e0db79f0e8129046175f2f245` of LLNL/zfp. All
of this runs in continuous integration for every push:

- **Reference checksums.** All 432 checksums in `tests/constants/checksums` match on
  native, wasm and wasm-gc. On js 424 match; the other 8 have signaling NaNs as
  input, which JavaScript turns into quiet NaNs before this library sees them.
- **Random arrays against the C library**, 20000 of them, with headers, strides and
  expert parameters. 19992 give identical bytes and values. The other 8 contain
  blocks of tiny numbers in a lossy mode, where the reference converts an infinity
  to an integer, which C leaves undefined. The C program marks such cases by itself,
  and a difference anywhere else is a failure.
- **Exchange with zfpy 1.0.1**, 4000 random arrays of all types, dimensionalities
  and modes, with and without header. This library reads what zfpy has written, zfpy
  reads what this library has written, and the bytes are identical. 60 small arrays
  from zfpy are part of the unit tests.
- **Zarr and HDF5 files** of other software, as described above.
- The unit tests run on all four backends on Linux, and on macOS and Windows on the
  native one.

To repeat it:

    moon test --target native            # or wasm, wasm-gc, js
    moon run --release --target native cmd/conformance

    # against the C library; ZFP is a checkout of the commit above
    cc -O2 -I$ZFP/include tools/differential.c $ZFP/src/zfp.c $ZFP/src/bitstream.c \
      $ZFP/src/encode??.c $ZFP/src/decode??.c -lm -o differential
    ./differential 20000 > expected.txt
    moon run --release --target native cmd/differential 20000 > actual.txt
    python3 tools/compare_differential.py expected.txt actual.txt

    # against zfpy; needs: pip install numpy zfpy==1.0.1
    python3 tools/zfpy_exchange.py make 4000 > from_zfpy.txt
    moon run --release --target native examples/exchange from_zfpy.txt from_moonbit.txt
    python3 tools/zfpy_exchange.py check from_zfpy.txt from_moonbit.txt

## Speed

Milliseconds to compress / decompress 64 x 64 x 64 doubles (2 MB) on one core of an
Apple M6, best of many runs. Repeat with `moon bench --release --target native`.

| Mode | C, `-O3` | native | wasm-gc | js |
| --- | --- | --- | --- | --- |
| `FixedRate(16)` | 1.5 / 1.2 | 2.9 / 2.3 | 4.6 / 4.0 | 26 / 20 |
| `FixedAccuracy(1e-6)` | 1.3 / 0.9 | 2.1 / 1.9 | 3.0 / 3.0 | 25 / 19 |
| `Reversible` | 2.2 / 2.1 | 3.8 / 3.0 | 5.5 / 5.5 | 23 / 14 |

## How this port was made

The first version was written in one evening with AI coding tools. Nothing here
is trusted because it was reviewed; it is trusted because the 432 reference
checksums, the differential run against the C library and the mutation checks
agree. [docs/porting-notes.zh.md](docs/porting-notes.zh.md) (Chinese) records what
those checks caught and what they did not.

## Differences from the original

- Lossy modes reject infinities and NaNs. The original has undefined behaviour.
- Blocks of tiny numbers, below 2^-98 in single and 2^-962 in double precision, keep
  their precision in lossy modes. The original has undefined behaviour and returns
  wrong values.
- With `Expert` limits that ask for lossless coding and a minimum block size, blocks
  of zeros are padded to that size. The original does not pad them when writing but
  skips the padding when reading, and misreads everything that follows.
  `tools/upstream_checks.c` shows this and the previous point.
- `FixedAccuracy` is an error for integers, and so is an `Expert` limit too small for
  the exponent of a block. The original ignores both.
- zfpy 1.0.1 [ignores rates](https://github.com/LLNL/zfp/issues/328) below 9 (single)
  or 12 (double precision) bits per block, but stores them in the header. This library
  reads such streams like the original does, and does not write them.

## License

BSD 3-Clause. zfp is Copyright (c) 2014-2023, Lawrence Livermore National Security,
LLC; see `LICENSE.zfp` and `NOTICE.zfp`.
