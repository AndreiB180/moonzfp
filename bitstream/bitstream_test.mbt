///|
test "bits come back in the order they were written" {
  let w = @bitstream.BitWriter::new(capacity_bits=1)
  let mut state = 12345U
  let written : Array[(UInt32, Int32)] = []
  for i in 0..<500 {
    state = state * 1664525U + 1013904223U
    let count = i % 33
    let value = if count == 32 { state } else { state & ((1U << count) - 1U) }
    written.push((value, count))
    // garbage above `count` must be ignored
    w.write_bits(
      if count == 32 {
        value
      } else {
        value | (state << count)
      },
      count,
    )
  }
  let position = w.position()
  let bytes = w.finish()
  assert_eq(bytes.length() % 8, 0)
  let r = @bitstream.BitReader::new(bytes)
  for item in written {
    let (value, count) = item
    assert_eq(r.read_bits(count), value)
  }
  assert_eq(r.position(), position)
  assert_false(r.overrun())
}

///|
test "64-bit values and byte order" {
  let w = @bitstream.BitWriter::new()
  w.write_bits(5, 3)
  w.write_bits64(0x0123456789abcdefUL, 64)
  w.write_bits64(0x1ffffffffffUL, 33)
  let bytes = w.finish()
  assert_eq(bytes.length(), 16)
  let r = @bitstream.BitReader::new(bytes)
  assert_eq(r.read_bits(3), 5)
  assert_eq(r.read_bits64(64), 0x0123456789abcdefUL)
  assert_eq(r.read_bits64(33), 0x1ffffffffUL)
  let w = @bitstream.BitWriter::new()
  w.write_bits(0x04030201, 32)
  assert_eq(w.finish(), b"\x01\x02\x03\x04\x00\x00\x00\x00")
}

///|
test "zero runs stop at the one bit or at the limit" {
  let w = @bitstream.BitWriter::new()
  w.write_zeros(70)
  w.write_bits(1, 1)
  w.write_zeros(5)
  let bytes = w.finish()
  let r = @bitstream.BitReader::new(bytes)
  assert_eq(r.read_zero_run(30), 30)
  assert_eq(r.read_zero_run(100), 40)
  assert_eq(r.position(), 71L)
  assert_eq(r.read_zero_run(0), 0)
  assert_eq(r.read_zero_run(5), 5)
}

///|
test "skip and align agree with reading" {
  let w = @bitstream.BitWriter::new()
  for i in 0..<40 {
    w.write_bits(i.reinterpret_as_uint(), 7)
  }
  let bytes = w.finish()
  for n in 0..<200 {
    for lead in 0..<4 {
      let a = @bitstream.BitReader::new(bytes)
      let b = @bitstream.BitReader::new(bytes)
      ignore(a.read_bits(lead * 5))
      ignore(b.read_bits(lead * 5))
      a.skip(n)
      for _ in 0..<n {
        ignore(b.read_bits(1))
      }
      assert_eq(a.position(), b.position())
      assert_eq(a.read_bits(13), b.read_bits(13))
      a.align()
      assert_eq(a.position() % 64L, 0L)
    }
  }
}

///|
test "reading past the end yields zeros and is reported" {
  let r = @bitstream.BitReader::new(b"\xff\xff\xff\xff\xff")
  assert_eq(r.read_bits(32), 0xffffffffU)
  assert_false(r.overrun())
  assert_eq(r.read_bits(16), 0xffU)
  assert_true(r.overrun())
  assert_eq(r.read_bits(32), 0U)
}
