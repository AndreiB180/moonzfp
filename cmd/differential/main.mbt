///|
/// Prints the same lines as tools/differential.c, computed with this library.
/// The two outputs must be identical.
priv struct Source {
  mut state : UInt64
}

///|
fn Source::next(self : Source) -> UInt64 {
  self.state = self.state * 6364136223846793005UL + 1442695040888963407UL
  self.state ^ (self.state >> 33)
}

///|
fn Source::below(self : Source, n : Int32) -> Int32 {
  ((self.next() >> 8) % n.to_uint64()).to_int()
}

///|
fn fnv(hash : UInt64, word : UInt64) -> UInt64 {
  (hash ^ word) * 1099511628211UL
}

///|
const FNV : UInt64 = 14695981039346656037

///|
fn hex(value : UInt64) -> String {
  value.to_string(radix=16).pad_start(16, '0')
}

///|
fn[S : @zfp.Scalar] round_trip(
  length : Int32,
  fill : ((Int32, UInt64) -> Unit) -> Unit,
  from_bits : (UInt64) -> S,
  to_bits : (S) -> UInt64,
  shape : @zfp.Shape,
  mode : @zfp.Mode,
  strides : Array[Int32],
  offset : Int32,
) -> (Int32, UInt64, UInt64) raise {
  let data : FixedArray[S] = FixedArray::make(length, from_bits(0))
  fill((at, bits) => data[at] = from_bits(bits))
  let bytes = @zfp.compress(data[:], shape, mode, strides~, offset~)
  let mut h1 = FNV
  for byte in bytes {
    h1 = fnv(h1, byte.to_uint64())
  }
  data.fill(from_bits(0))
  @zfp.decompress_into(bytes, data.mut_view(), strides~, offset~) |> ignore
  let mut h2 = FNV
  for x in data {
    h2 = fnv(h2, to_bits(x))
  }
  (bytes.length(), h1, h2)
}

///|
fn run_case(c : Int32) -> Unit raise {
  let source = { state: c.to_uint64(), }
  source.next() |> ignore
  let limit = [50, 14, 9, 6]
  let scalar = source.below(4)
  let rank = 1 + source.below(4)
  let n = [1, 1, 1, 1]
  let mut total = 1
  for d in 0..<rank {
    n[d] = 1 + source.below(limit[rank - 1])
    total *= n[d]
  }
  let layout = source.below(4)
  let strides = Array::make(rank, 0)
  let offset = if layout == 1 { total - 1 } else { 0 }
  for d = 0, step = 1; d < rank; d = d + 1 {
    let axis = if layout == 3 { rank - 1 - d } else { d }
    strides[axis] = match layout {
      1 => -step
      2 => 2 * step
      _ => step
    }
    continue d + 1, step * n[axis]
  }
  let real = scalar >= 2
  let width = if scalar % 2 == 1 { 64 } else { 32 }
  let mut kind = source.below(5)
  if kind == 2 && !real {
    kind = 1
  }
  let mut p0 = 0
  let mut p1 = 0
  let mut p2 = 0
  let mut p3 = 0
  let mode : @zfp.Mode = match kind {
    0 => {
      p0 = 1 + source.below(8 * width)
      FixedRate(p0.to_double() / 8)
    }
    1 => {
      p0 = 1 + source.below(64)
      FixedPrecision(p0)
    }
    2 => {
      p0 = source.below(50) - 30
      FixedAccuracy(@math.scalbn(1.5, p0))
    }
    3 => Reversible
    _ => {
      p0 = source.below(200)
      p1 = p0 + 20 + source.below(3000)
      p2 = 1 + source.below(64)
      p3 = source.below(60) - 40
      Expert({
        min_bits: p0,
        max_bits: p1,
        max_precision: p2,
        min_exponent: p3,
      })
    }
  }
  let data_kind = source.below(if kind == 3 { 6 } else { 5 })
  let scale = source.below(40) - 20
  let a = (source.below(100) - 50).to_int64()
  let b = (source.below(1000) - 500).to_int64()
  fn fill(put : (Int32, UInt64) -> Unit) {
    for i in 0..<total {
      let mut at = offset
      for d = 0, rest = i; d < rank; d = d + 1, rest = rest / n[d] {
        at += rest % n[d] * strides[d]
      }
      let r = source.next()
      let i = i.to_int64()
      let v = match data_kind {
        0 => a * i * i + b * i
        1 => (r >> 44).reinterpret_as_int64() - 524288
        2 => r.reinterpret_as_int64() >> (if width == 32 { 34 } else { 2 })
        3 => if r % 7 == 0 { (r >> 50).reinterpret_as_int64() } else { 0 }
        4 => -a
        _ => (r >> 48).reinterpret_as_int64() - 32768
      }
      let bits = match scalar {
        0 => v.to_int().reinterpret_as_uint().to_uint64()
        1 => v.reinterpret_as_uint64()
        2 =>
          if data_kind == 2 {
            let u = (r >> 32).to_uint()
            (if (u & 0x7f800000) == 0x7f800000 { u ^ 0x40000000 } else { u }).to_uint64()
          } else {
            let e = if data_kind == 5 { -149 + scale + 20 } else { scale }
            let x = @math.scalbn(v.to_int().to_double(), e)
            Float::from_double(x).reinterpret_as_uint().to_uint64()
          }
        _ =>
          if data_kind == 2 {
            if ((r >> 52) & 0x7ff) == 0x7ff {
              r ^ (1UL << 62)
            } else {
              r
            }
          } else {
            let e = if data_kind == 5 { -1074 + scale + 20 } else { scale }
            @math.scalbn(v.to_double(), e).reinterpret_as_uint64()
          }
      }
      put(at, bits)
    }
  }

  let shape : @zfp.Shape = match rank {
    1 => D1(n[0])
    2 => D2(n[0], n[1])
    3 => D3(n[0], n[1], n[2])
    _ => D4(n[0], n[1], n[2], n[3])
  }
  let (size, h1, h2) = match scalar {
    0 =>
      round_trip(
        2 * total,
        fill,
        x => x.to_int(),
        x => x.reinterpret_as_uint().to_uint64(),
        shape,
        mode,
        strides,
        offset,
      )
    1 =>
      round_trip(
        2 * total,
        fill,
        x => x.reinterpret_as_int64(),
        x => x.reinterpret_as_uint64(),
        shape,
        mode,
        strides,
        offset,
      )
    2 =>
      round_trip(
        2 * total,
        fill,
        x => Float::reinterpret_from_uint(x.to_uint()),
        x => x.reinterpret_as_uint().to_uint64(),
        shape,
        mode,
        strides,
        offset,
      )
    _ =>
      round_trip(
        2 * total,
        fill,
        x => x.reinterpret_as_double(),
        x => x.reinterpret_as_uint64(),
        shape,
        mode,
        strides,
        offset,
      )
  }
  println(
    "\{c} type\{scalar} \{n[0]}x\{n[1]}x\{n[2]}x\{n[3]} layout\{layout} mode\{kind} \{p0} \{p1} \{p2} \{p3} kind\{data_kind} \{size} \{hex(h1)} \{hex(h2)}",
  )
}

///|
fn main {
  // JavaScript puts the interpreter and the script in front of the arguments
  let cases = match @env.args() {
    [.., count] => @string.parse_int(count) catch { _ => 1000 }
    _ => 1000
  }
  for c in 0..<cases {
    run_case(c) catch {
      error => println("\{c} \{error}")
    }
  }
}
