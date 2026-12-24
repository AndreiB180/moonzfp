# Changelog

## Unreleased

- `LICENSE` is the plain text of the BSD 3-Clause License again, so that programs
  recognize it. What it said about the origin of this library is now in `NOTICE`.
- A Chinese README and this changelog.
- A second workflow checks the library with the newest MoonBit release. The first one
  keeps its fixed version, so that its results can be repeated.

## 0.1.0 (2026-12-24)

The first release.

- Compresses and decompresses arrays of `Int`, `Int64`, `Float` and `Double` with one to
  four dimensions, in the modes fixed rate, fixed precision, fixed accuracy, reversible
  and expert, with or without a header, contiguous or with strides.
- `FixedRateReader` reads elements and boxes without decompressing the rest.
- Examples read a Zarr array and an HDF5 file that other software has compressed.
- The streams are those of LLNL zfp and zfpy 1.0.1.
